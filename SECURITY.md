# Security Policy / 安全策略

## Reporting a vulnerability / 报告安全问题

Please **do not** open a public issue for security vulnerabilities. Use GitHub's private
vulnerability reporting instead: go to the repository's **Security** tab → **Report a vulnerability**.

请**不要**通过公开 Issue 报告安全问题。请使用 GitHub 私密漏洞报告：仓库 **Security** 标签页 → **Report a vulnerability**。

When reporting, please include the affected version, KOReader platform, reproduction steps and any
relevant logs with secrets removed. Please do not include real server addresses, API keys, passwords or
personal library data.

## Scope / 范围

- The KOReader plugin source in this repository (`kavitabooks.koplugin/`).
- Release scripts and CI workflows in this repository.

Out of scope: vulnerabilities in KOReader itself, Kavita, OPDS/WebDAV/kosync servers, or third-party
services — please report those to their respective maintainers.

## Supported versions / 支持的版本

Only the latest stable `0.1.x` release is supported with security fixes.

## Credentials / 凭据

API keys, passwords and server addresses are stored on-device in KOReader's
`settings/kavitabooks.lua`. Never paste real credentials into issues, discussions or reports.

## Security model / 安全模型

- No telemetry, analytics or bundled server addresses: network requests only go to the book source, progress service and fixed HTTPS update URL that you configure. / 无遥测、无统计上报、无内置服务器地址；网络请求只发往你配置的书源、进度服务和固定更新地址。
- API keys and passwords are stored **in plaintext** in `settings/kavitabooks.lua` on the device — protect device access. They are sent only in request headers (masked in Kavita OPDS URL segments) and are not written to logs. Local logs may still contain book titles or download paths; redact before sharing. / API Key 与密码以**明文**保存在本机 `settings/kavitabooks.lua`，请保管好设备；仅随对应请求头发送（Kavita OPDS URL 路径段会掩码），不写入日志。本地日志可能含书名或下载路径，公开求助前请先脱敏。
- Credentialed requests do not follow cross-origin or cross-port redirects; responses have size caps. Self-update is HTTPS-only and verifies path, size and SHA-256 per file before atomic replacement, with rollback on failure. / 带凭据的请求不跟随跨域 / 跨端口重定向；网络响应有大小上限；自更新强制 HTTPS，逐文件核对路径、大小与 SHA-256 后原子替换，失败回滚。
