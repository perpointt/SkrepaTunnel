package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"sort"
	"time"
)

const clashBaseURL = "http://127.0.0.1:9090"

type ClashClient struct {
	httpClient *http.Client
}

func NewClashClient() *ClashClient {
	return &ClashClient{
		httpClient: &http.Client{Timeout: 2500 * time.Millisecond},
	}
}

func (c *ClashClient) IsUp() bool {
	req, err := http.NewRequest(http.MethodGet, clashBaseURL+"/version", nil)
	if err != nil {
		return false
	}
	client := &http.Client{Timeout: 1200 * time.Millisecond}
	resp, err := client.Do(req)
	if err != nil {
		return false
	}
	defer resp.Body.Close()
	return resp.StatusCode == http.StatusOK || resp.StatusCode == http.StatusUnauthorized
}

func (c *ClashClient) GetProxyGroup(secret string) (now string, all []string, err error) {
	req, err := http.NewRequest(http.MethodGet, clashBaseURL+"/proxies/proxy-select", nil)
	if err != nil {
		return "", nil, err
	}
	if secret != "" {
		req.Header.Set("Authorization", "Bearer "+secret)
	}
	resp, err := c.httpClient.Do(req)
	if err != nil {
		return "", nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return "", nil, fmt.Errorf("clash API HTTP %d", resp.StatusCode)
	}
	var group ClashProxyGroup
	if err := json.NewDecoder(resp.Body).Decode(&group); err != nil {
		return "", nil, err
	}
	filtered := make([]string, 0, len(group.All))
	for _, tag := range group.All {
		if tag != "direct" {
			filtered = append(filtered, tag)
		}
	}
	return group.Now, filtered, nil
}

func (c *ClashClient) SelectOutbound(secret, tag string) error {
	body, _ := json.Marshal(map[string]string{"name": tag})
	req, err := http.NewRequest(http.MethodPut, clashBaseURL+"/proxies/proxy-select", bytes.NewReader(body))
	if err != nil {
		return err
	}
	req.Header.Set("Content-Type", "application/json")
	if secret != "" {
		req.Header.Set("Authorization", "Bearer "+secret)
	}
	resp, err := c.httpClient.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("clash API HTTP %d", resp.StatusCode)
	}
	return nil
}

func (c *ClashClient) GetConnections(secret string) (ClashConnectionsResponse, error) {
	req, err := http.NewRequest(http.MethodGet, clashBaseURL+"/connections", nil)
	if err != nil {
		return ClashConnectionsResponse{}, err
	}
	if secret != "" {
		req.Header.Set("Authorization", "Bearer "+secret)
	}
	resp, err := c.httpClient.Do(req)
	if err != nil {
		return ClashConnectionsResponse{}, err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return ClashConnectionsResponse{}, fmt.Errorf("clash API HTTP %d", resp.StatusCode)
	}
	var decoded ClashConnectionsResponse
	if err := json.NewDecoder(resp.Body).Decode(&decoded); err != nil {
		return ClashConnectionsResponse{}, err
	}
	if decoded.Connections == nil {
		decoded.Connections = []ClashConnection{}
	}
	sort.Slice(decoded.Connections, func(i, j int) bool {
		return decoded.Connections[i].Start > decoded.Connections[j].Start
	})
	return decoded, nil
}

// TestProxyDelay probes real round-trip latency in milliseconds through Clash API.
func (c *ClashClient) TestProxyDelay(secret, tag string) (int, error) {
	endpoint := fmt.Sprintf(
		"%s/proxies/%s/delay?timeout=4000&url=%s",
		clashBaseURL,
		url.PathEscape(tag),
		url.QueryEscape("https://www.gstatic.com/generate_204"),
	)
	req, err := http.NewRequest(http.MethodGet, endpoint, nil)
	if err != nil {
		return 0, err
	}
	if secret != "" {
		req.Header.Set("Authorization", "Bearer "+secret)
	}
	client := &http.Client{Timeout: 5 * time.Second}
	resp, err := client.Do(req)
	if err != nil {
		return 0, err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return 0, fmt.Errorf("clash delay HTTP %d", resp.StatusCode)
	}
	var res struct {
		Delay int `json:"delay"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&res); err != nil {
		return 0, err
	}
	return res.Delay, nil
}
