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
