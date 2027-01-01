import SwiftUI
import Foundation

private struct AIAnswer: Decodable {
    let reply: String?
    let details: [String]?
    let ticket: String?
    let error: String?
}

struct AIChatPanel: View {
    let projectID: String
    @AppStorage("ai.mode") private var mode = "codex"
    @AppStorage("ai.endpoint") private var endpoint = "https://api.openai.com/v1"
    @AppStorage("ai.apiModel") private var apiModel = ""
    @AppStorage("ai.codexModel") private var codexModel = ""
    @State private var secret = ""
    @State private var preview = false
    @State private var settings = false
    @State private var prompt = ""
    @State private var messages: [String] = []
    @State private var ticket = ""
    @State private var busy = false
    @State private var issue = ""
    private let env = ProcessInfo.processInfo.environment

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(mode == "codex" ? "Codex · ChatGPT" : "自定义 API", systemImage: "sparkles")
                    .font(.headline)
                Spacer()
                Button { messages.removeAll(); ticket = ""; issue = "" } label: {
                    Image(systemName: "plus.bubble")
                }.help("清空对话").disabled(busy)
                Button { settings = true } label: { Image(systemName: "gearshape") }
                    .disabled(busy).help("连接设置")
            }.buttonStyle(.borderless)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if messages.isEmpty {
                            Text("想怎么改这张图？").font(.title3.bold())
                            Text("先生成方案，确认后再修改。可调曝光、冷暖、颗粒、模糊、黑白、反相，也能加文字或改图层显隐和透明度。")
                                .foregroundStyle(.secondary)
                            ForEach(["提亮一点，保留自然肤色", "调成暖色，加少量胶片颗粒", "解释当前图层，不改图"], id: \.self) { example in
                                Button(example) { prompt = example }.buttonStyle(.link)
                            }
                        }
                        ForEach(messages.indices, id: \.self) { i in
                            Text(verbatim: messages[i]).textSelection(.enabled)
                                .padding(9).frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
                        }
                        if !issue.isEmpty { Text(verbatim: issue).foregroundStyle(.orange).textSelection(.enabled) }
                        Color.clear.frame(height: 1).id("bottom")
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.onChange(of: messages.count) { _, _ in proxy.scrollTo("bottom") }
            }
            if busy {
                HStack { ProgressView().controlSize(.small); Text("处理中，请保持当前画布打开…") }
            } else if !ticket.isEmpty {
                HStack {
                    Button("应用方案") { send("apply") }.buttonStyle(.borderedProminent)
                    Button("放弃") { ticket = ""; messages.append("方案已放弃。") }
                }
            }
            Divider()
            Toggle("附带画布预览（最长边 960 px）", isOn: $preview).disabled(busy)
            Text("发送会共享问题、当前对话和图层摘要给所选模型。密钥仅在本次面板内保留。")
                .font(.caption).foregroundStyle(.secondary)
            TextField("描述效果或问我怎么做", text: $prompt, axis: .vertical)
                .lineLimit(2...5).textFieldStyle(.roundedBorder).disabled(busy)
            HStack {
                Button("撤销一步") { send("undo") }.help("撤销编辑器上一步，整套方案可能包含多步")
                Spacer()
                Button("发送") { send("plan") }.buttonStyle(.borderedProminent)
                    .disabled(prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !ticket.isEmpty)
            }.disabled(busy)
        }
        .padding(12)
        .sheet(isPresented: $settings) { connectionSettings }
    }

    private var connectionSettings: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("连接设置").font(.title2.bold())
            Picker("方式", selection: $mode) {
                Text("Codex 订阅").tag("codex")
                Text("自定义 API").tag("api")
            }.pickerStyle(.segmented)
            if mode == "codex" {
                Text("使用本机 Codex CLI 的 ChatGPT 登录和可用额度。请先在终端运行 codex login。")
                TextField("模型名（留空使用 Codex 默认）", text: $codexModel)
            } else {
                Text("支持 OpenAI 兼容的 Chat Completions。切换地址会清空密钥。")
                TextField("API 地址，例如 https://example.com/v1", text: $endpoint)
                    .onChange(of: endpoint) { _, _ in secret = "" }
                SecureField("API Key（本机免密服务可留空）", text: $secret)
                TextField("模型名", text: $apiModel)
            }
            HStack { Spacer(); Button("完成") { settings = false }.keyboardShortcut(.defaultAction) }
        }
        .textFieldStyle(.roundedBorder).padding(22).frame(width: 420)
        .onChange(of: mode) { _, _ in resetContext() }
        .onChange(of: endpoint) { _, _ in resetContext() }
    }

    private func resetContext() {
        messages = []
        ticket = ""
        issue = ""
        preview = false
    }

    private func send(_ action: String) {
        guard !busy, let port = env["COMPOSITOR_AI_PORT"].flatMap({ UInt16($0) }),
              let token = env["COMPOSITOR_AI_TOKEN"],
              let url = URL(string: "http://127.0.0.1:\(port)/") else {
            issue = "请退出这个版本，再用 Start.command 启动本地助手。"
            return
        }
        var payload: [String: Any] = ["action": action, "project": projectID, "ticket": ticket]
        if action == "plan" {
            payload["history"] = String(messages.suffix(6).joined(separator: "\n").suffix(2200))
            payload["text"] = String(prompt.prefix(3000))
            payload["vision"] = preview
            payload["mode"] = mode
            payload["model"] = mode == "api" ? apiModel : codexModel
            if mode == "api" { payload["url"] = endpoint; payload["key"] = secret }
            messages.append("你 · " + String(prompt.prefix(3000)))
            prompt = ""
        }
        ticket = ""
        issue = ""
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                var req = URLRequest(url: url, timeoutInterval: 360)
                req.httpMethod = "POST"
                req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.httpBody = try JSONSerialization.data(withJSONObject: payload)
                let config = URLSessionConfiguration.ephemeral
                config.connectionProxyDictionary = [:]
                let client = URLSession(configuration: config)
                defer { client.finishTasksAndInvalidate() }
                let (data, _) = try await client.data(for: req)
                let answer = try JSONDecoder().decode(AIAnswer.self, from: data)
                if let error = answer.error { issue = error; return }
                ticket = answer.ticket ?? ""
                let steps = (answer.details ?? []).map { "\n• " + $0 }.joined()
                messages.append("助手 · " + (answer.reply ?? "") + steps)
            } catch {
                issue = "本机助手连接失败，请检查启动终端和画布状态。\(error.localizedDescription)"
            }
        }
    }
}
