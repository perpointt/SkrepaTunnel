//go:build !windows

package main

import (
	"fmt"
	"os/exec"
)

func hideCmdWindow(_ *exec.Cmd) {}

func IsWindowsAdmin() bool { return false }

func ElevateSelf(_ string) error {
	return fmt.Errorf("elevation is only supported on Windows")
}

type SystemController struct {
	paths AppPaths
}

func NewSystemController(paths AppPaths) *SystemController {
	return &SystemController{paths: paths}
}

func (c *SystemController) Status(clash *ClashClient) CtlStatus {
	return CtlStatus{
		ClashApiUp:      clash.IsUp(),
		ActiveInterface: "stub",
		NetworkService:  "Non-Windows",
		IsAdmin:         false,
	}
}

func (c *SystemController) Start(_ *ClashClient) error {
	return fmt.Errorf("Windows-only controller")
}

func (c *SystemController) Stop() error { return nil }

func (c *SystemController) Reload(_ *ClashClient, _ bool) error {
	_, _, err := BuildConfigs(c.paths, "", c.paths.Singbox)
	return err
}

func (c *SystemController) KillSwitchOn() error {
	return fmt.Errorf("Windows-only controller")
}

func (c *SystemController) KillSwitchOff() error { return nil }

func (c *SystemController) EmergencyOff() error { return nil }
