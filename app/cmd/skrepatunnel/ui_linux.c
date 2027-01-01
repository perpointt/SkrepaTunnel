//go:build linux

#include <gtk/gtk.h>
#include <webkit2/webkit2.h>
#include <libayatana-appindicator/app-indicator.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern int goLinuxNeedsStopOnQuit(void);
extern void goLinuxToggleVPN(void);
extern void goLinuxToggleKS(void);
extern void goLinuxEmergencyReset(void);
extern void goLinuxStopBeforeQuit(void);

static GtkWidget *g_window = NULL;
static AppIndicator *g_indicator = NULL;
static GtkWidget *g_status_item = NULL;
static GtkWidget *g_vpn_item = NULL;
static GtkWidget *g_ks_item = NULL;
static gboolean g_explicit_quit = FALSE;

static void show_main_window(void) {
    if (!g_window) return;
    gtk_widget_show_all(g_window);
    gtk_window_deiconify(GTK_WINDOW(g_window));
    gtk_window_present(GTK_WINDOW(g_window));
}

static gboolean on_delete_event(GtkWidget *widget, GdkEvent *event, gpointer data) {
    (void)event;
    (void)data;
    if (!g_explicit_quit) {
        gtk_widget_hide(widget);
        return TRUE; // Keep running in tray
    }
    return FALSE;
}

static void on_menu_open(GtkMenuItem *item, gpointer data) {
    (void)item; (void)data;
    show_main_window();
}

static void on_menu_toggle_vpn(GtkMenuItem *item, gpointer data) {
    (void)item; (void)data;
    goLinuxToggleVPN();
}

static void on_menu_toggle_ks(GtkMenuItem *item, gpointer data) {
    (void)item; (void)data;
    goLinuxToggleKS();
}

static void on_menu_reset(GtkMenuItem *item, gpointer data) {
    (void)item; (void)data;
    goLinuxEmergencyReset();
}

static void on_menu_quit(GtkMenuItem *item, gpointer data) {
    (void)item; (void)data;
    if (goLinuxNeedsStopOnQuit() != 0) {
        GtkWidget *dlg = gtk_message_dialog_new(
            GTK_WINDOW(g_window),
            GTK_DIALOG_MODAL,
            GTK_MESSAGE_WARNING,
            GTK_BUTTONS_NONE,
            "Выйти из SkrepaTunnel?"
        );
        gtk_message_dialog_format_secondary_text(
            GTK_MESSAGE_DIALOG(dlg),
            "VPN или Kill Switch сейчас активны. При выходе они будут отключены, а сеть возвращена в обычный режим."
        );
        gtk_dialog_add_button(GTK_DIALOG(dlg), "Отмена", GTK_RESPONSE_CANCEL);
        gtk_dialog_add_button(GTK_DIALOG(dlg), "Остановить и выйти", GTK_RESPONSE_ACCEPT);
        gint resp = gtk_dialog_run(GTK_DIALOG(dlg));
        gtk_widget_destroy(dlg);
        if (resp != GTK_RESPONSE_ACCEPT) {
            return;
        }
        goLinuxStopBeforeQuit();
    }
    g_explicit_quit = TRUE;
    gtk_main_quit();
}

static gboolean is_loopback_uri(const char *uri) {
    if (!uri) return FALSE;
    return g_str_has_prefix(uri, "http://127.0.0.1") ||
           g_str_has_prefix(uri, "http://localhost") ||
           g_str_has_prefix(uri, "http://[::1]");
}

static gboolean on_decide_policy(WebKitWebView *web_view, WebKitPolicyDecision *decision, WebKitPolicyDecisionType type, gpointer user_data) {
    (void)web_view; (void)user_data;
    if (type == WEBKIT_POLICY_DECISION_TYPE_NAVIGATION_ACTION ||
        type == WEBKIT_POLICY_DECISION_TYPE_NEW_WINDOW_ACTION) {
        WebKitNavigationPolicyDecision *nav_dec = WEBKIT_NAVIGATION_POLICY_DECISION(decision);
        WebKitNavigationAction *action = webkit_navigation_policy_decision_get_navigation_action(nav_dec);
        WebKitURIRequest *req = webkit_navigation_action_get_request(action);
        const char *uri = webkit_uri_request_get_uri(req);
        if (uri && !is_loopback_uri(uri)) {
            g_app_info_launch_default_for_uri(uri, NULL, NULL);
            webkit_policy_decision_ignore(decision);
            return TRUE;
        }
    }
    return FALSE;
}

typedef struct {
    int vpn_on;
    int ks_on;
    char *subtitle;
} TrayUpdateData;

static gboolean apply_tray_update(gpointer data) {
    TrayUpdateData *d = (TrayUpdateData *)data;
    if (g_status_item) {
        char buf[256];
        snprintf(buf, sizeof(buf), "SkrepaTunnel · %s", d->subtitle ? d->subtitle : "");
        gtk_menu_item_set_label(GTK_MENU_ITEM(g_status_item), buf);
    }
    if (g_vpn_item) {
        gtk_menu_item_set_label(GTK_MENU_ITEM(g_vpn_item), d->vpn_on ? "Выключить VPN" : "Включить VPN");
    }
    if (g_ks_item) {
        gtk_menu_item_set_label(GTK_MENU_ITEM(g_ks_item), d->ks_on ? "Выключить Kill Switch" : "Включить Kill Switch");
    }
    if (g_indicator) {
        const char *icon = "skrepatunnel";
        app_indicator_set_icon_full(g_indicator, icon, d->subtitle ? d->subtitle : "SkrepaTunnel");
    }
    free(d->subtitle);
    free(d);
    return G_SOURCE_REMOVE;
}

void skrepa_linux_update_tray(int vpn_on, int ks_on, const char *subtitle) {
    TrayUpdateData *d = (TrayUpdateData *)malloc(sizeof(TrayUpdateData));
    if (!d) return;
    d->vpn_on = vpn_on;
    d->ks_on = ks_on;
    d->subtitle = subtitle ? strdup(subtitle) : strdup("");
    g_idle_add(apply_tray_update, d);
}

static gboolean idle_show_window(gpointer data) {
    (void)data;
    show_main_window();
    return G_SOURCE_REMOVE;
}

void skrepa_linux_show_window(void) {
    g_idle_add(idle_show_window, NULL);
}

static gboolean idle_quit_now(gpointer data) {
    (void)data;
    g_explicit_quit = TRUE;
    gtk_main_quit();
    return G_SOURCE_REMOVE;
}

void skrepa_linux_quit_now(void) {
    g_idle_add(idle_quit_now, NULL);
}

typedef struct {
    GMutex mutex;
    GCond cond;
    gboolean done;
    char *result;
} PickAppCtx;

static gboolean idle_pick_app(gpointer data) {
    PickAppCtx *ctx = (PickAppCtx *)data;
    GtkWidget *dialog = gtk_file_chooser_dialog_new(
        "Выбери исполняемый файл приложения",
        GTK_WINDOW(g_window),
        GTK_FILE_CHOOSER_ACTION_OPEN,
        "Отмена", GTK_RESPONSE_CANCEL,
        "Выбрать", GTK_RESPONSE_ACCEPT,
        NULL
    );
    gtk_file_chooser_set_current_folder(GTK_FILE_CHOOSER(dialog), "/usr/bin");

    if (gtk_dialog_run(GTK_DIALOG(dialog)) == GTK_RESPONSE_ACCEPT) {
        char *filename = gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(dialog));
        if (filename) {
            char *base = g_path_get_basename(filename);
            if (base) {
                ctx->result = strdup(base);
                g_free(base);
            }
            g_free(filename);
        }
    }
    gtk_widget_destroy(dialog);

    g_mutex_lock(&ctx->mutex);
    ctx->done = TRUE;
    g_cond_signal(&ctx->cond);
    g_mutex_unlock(&ctx->mutex);
    return G_SOURCE_REMOVE;
}

char* skrepa_linux_pick_app(void) {
    PickAppCtx ctx;
    g_mutex_init(&ctx.mutex);
    g_cond_init(&ctx.cond);
    ctx.done = FALSE;
    ctx.result = NULL;

    g_idle_add(idle_pick_app, &ctx);

    g_mutex_lock(&ctx.mutex);
    while (!ctx.done) {
        g_cond_wait(&ctx.cond, &ctx.mutex);
    }
    g_mutex_unlock(&ctx.mutex);

    g_cond_clear(&ctx.cond);
    g_mutex_clear(&ctx.mutex);
    return ctx.result;
}

void skrepa_linux_run(const char *url, const char *icon_path) {
    // Prevent blank screen / GBM buffer crash on Wayland + NVIDIA and virtual GPUs with WebKit2GTK 4.1
    setenv("WEBKIT_DISABLE_DMABUF_RENDERER", "1", 0);

    int argc = 0;
    char **argv = NULL;
    if (!gtk_init_check(&argc, &argv)) {
        fprintf(stderr, "ERROR: cannot open GTK display (check DISPLAY / WAYLAND_DISPLAY)\n");
        return;
    }

    GtkSettings *settings = gtk_settings_get_default();
    if (settings) {
        g_object_set(settings, "gtk-application-prefer-dark-theme", TRUE, NULL);
    }

    g_window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
    gtk_window_set_title(GTK_WINDOW(g_window), "SkrepaTunnel");
    gtk_window_set_default_size(GTK_WINDOW(g_window), 1040, 720);
    gtk_widget_set_size_request(g_window, 880, 620);
    gtk_window_set_position(GTK_WINDOW(g_window), GTK_WIN_POS_CENTER);
    if (icon_path && icon_path[0] != '\0') {
        gtk_window_set_icon_from_file(GTK_WINDOW(g_window), icon_path, NULL);
    }
    g_signal_connect(g_window, "delete-event", G_CALLBACK(on_delete_event), NULL);

    WebKitWebView *web_view = WEBKIT_WEB_VIEW(webkit_web_view_new());
    WebKitSettings *wk_settings = webkit_web_view_get_settings(web_view);
    if (getenv("SKREPA_DEBUG") != NULL) {
        webkit_settings_set_enable_developer_extras(wk_settings, TRUE);
    }
    g_signal_connect(web_view, "decide-policy", G_CALLBACK(on_decide_policy), NULL);
    gtk_container_add(GTK_CONTAINER(g_window), GTK_WIDGET(web_view));

    // Ayatana AppIndicator tray icon
    g_indicator = app_indicator_new("skrepatunnel", "skrepatunnel", APP_INDICATOR_CATEGORY_APPLICATION_STATUS);
    if (icon_path && icon_path[0] != '\0') {
        char *dir = g_path_get_dirname(icon_path);
        app_indicator_set_icon_theme_path(g_indicator, dir);
        g_free(dir);
    }
    app_indicator_set_status(g_indicator, APP_INDICATOR_STATUS_ACTIVE);

    GtkWidget *menu = gtk_menu_new();
    g_status_item = gtk_menu_item_new_with_label("SkrepaTunnel · Отключено");
    gtk_widget_set_sensitive(g_status_item, FALSE);
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), g_status_item);
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), gtk_separator_menu_item_new());

    GtkWidget *open_item = gtk_menu_item_new_with_label("Открыть SkrepaTunnel");
    g_signal_connect(open_item, "activate", G_CALLBACK(on_menu_open), NULL);
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), open_item);
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), gtk_separator_menu_item_new());

    g_vpn_item = gtk_menu_item_new_with_label("Включить VPN");
    g_signal_connect(g_vpn_item, "activate", G_CALLBACK(on_menu_toggle_vpn), NULL);
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), g_vpn_item);

    g_ks_item = gtk_menu_item_new_with_label("Включить Kill Switch");
    g_signal_connect(g_ks_item, "activate", G_CALLBACK(on_menu_toggle_ks), NULL);
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), g_ks_item);

    GtkWidget *reset_item = gtk_menu_item_new_with_label("Восстановить сеть (сброс)");
    g_signal_connect(reset_item, "activate", G_CALLBACK(on_menu_reset), NULL);
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), reset_item);

    gtk_menu_shell_append(GTK_MENU_SHELL(menu), gtk_separator_menu_item_new());
    GtkWidget *quit_item = gtk_menu_item_new_with_label("Выйти");
    g_signal_connect(quit_item, "activate", G_CALLBACK(on_menu_quit), NULL);
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), quit_item);

    gtk_widget_show_all(menu);
    app_indicator_set_menu(g_indicator, GTK_MENU(menu));

    webkit_web_view_load_uri(web_view, url);
    gtk_widget_show_all(g_window);

    gtk_main();
}
