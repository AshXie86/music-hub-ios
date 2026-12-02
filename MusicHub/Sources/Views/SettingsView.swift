import SwiftUI

// MARK: - 设置
struct SettingsView: View {
    @AppStorage("server.baseURL") private var baseURL = ""
    @AppStorage("server.token") private var token = ""
    @State private var testing = false
    @State private var resultText: String?
    @State private var resultOK = false

    var body: some View {
        Form {
            Section("服务端") {
                TextField("地址，如 http://192.168.1.100:8600", text: $baseURL)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                TextField("Token", text: $token)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
            Section {
                Button {
                    Task { await test() }
                } label: {
                    if testing {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("测试连接")
                    }
                }
                if let resultText {
                    Label(resultText, systemImage: resultOK ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(resultOK ? Color.green : Color.red)
                        .font(.callout)
                }
            } header: {
                Text("连接测试")
            } footer: {
                Text("服务端跑在电脑上（npm start，端口 8600），iPhone 需与电脑同一 Wi-Fi。Token 在服务端启动日志或 data/token.txt 中查看。")
            }
        }
        .navigationTitle("设置")
    }

    private func test() async {
        testing = true
        resultText = nil
        do {
            let s = try await APIClient.shared.serverStatus()
            // status 端点免鉴权：再用一次带 token 的真实请求确认 token 正确（错了会带服务端中文提示）
            let account = try await APIClient.shared.account()
            resultOK = true
            resultText = "已连接 \(s.name) v\(s.version)，可用平台：\(s.providers.joined(separator: "、"))；token 有效，网易云\(account.loggedIn ? "已登录" : "未登录")"
        } catch {
            resultOK = false
            resultText = error.localizedDescription
        }
        testing = false
    }
}
