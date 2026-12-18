import AppKit
import SwiftUI

struct HelpDiagnosticsView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                faqCard(
                    title: "Как работает разделение трафика?",
                    body: "Через VPN идут только сайты, приложения и готовые списки из вкладки «Правила и сайты». Всё остальное (банки, Госуслуги, локальная сеть) идёт напрямую."
                )

                faqCard(
                    title: "Как работает Kill Switch?",
                    body: "Запрещает приложениям выходить в сеть мимо VPN. Пока он включён, реальный IP не утечёт даже при выключении VPN или обрыве связи. Для обычного интернета без VPN выключи Kill Switch."
                )

                faqCard(
                    title: "Сайт не открывается или тормозит?",
                    body: "Открой «Соединения» → фильтр «Напрямую» → обнови сайт в браузере → нажми «+ домен» рядом с нужным адресом. Поддомены и их IP подхватятся сами."
                )

                faqCard(
                    title: "Пропал интернет — что делать?",
                    body: "Нажми «Сбросить» в блоке «Восстановить сеть» на главном экране или в меню-баре. В крайнем случае выполни в Терминале: `sudo /usr/local/libexec/skrepa-ctl emergency-off`"
                )

                Divider()
                    .padding(.vertical, 4)

                // Diagnostics
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("Проверка серверов", systemImage: "stethoscope")
                            .font(.headline)
                        Spacer()
                        Button {
                            Task { await state.runTransportTest() }
                        } label: {
                            if state.runningTransportTest {
                                ProgressView().controlSize(.small)
                            } else {
                                Label("Запустить проверку", systemImage: "play.fill")
                            }
                        }
                        .disabled(state.runningTransportTest)
                    }

                    Text("Проверяет каждый включённый сервер: внешний IP, доступность сайтов и скорость.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if !state.transportTestOutput.isEmpty {
                        ScrollView {
                            Text(state.transportTestOutput)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                        }
                        .frame(height: 170)
                        .background(Color.black.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
                .padding(16)
                .background(Color(nsColor: .controlBackgroundColor))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.08), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 12))

                // Logs
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("Логи", systemImage: "doc.text.magnifyingglass")
                            .font(.headline)
                        Spacer()
                        Button("Копировать") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(state.logsText, forType: .string)
                            state.showToast("Логи скопированы", isError: false)
                        }
                        .disabled(state.logsText.isEmpty)

                        Button {
                            Task { await state.refreshLogs() }
                        } label: {
                            Label("Обновить", systemImage: "arrow.clockwise")
                        }
                    }

                    ScrollView {
                        Text(state.logsText.isEmpty ? "Лог пуст." : state.logsText)
                            .font(.system(.caption2, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                    }
                    .frame(height: 180)
                    .background(Color.black.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .padding(16)
                .background(Color(nsColor: .controlBackgroundColor))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.08), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .navigationTitle("Справка")
        .onAppear {
            Task { await state.refreshLogs() }
        }
    }

    private func faqCard(title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.headline)
            Text(.init(body))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.08), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
