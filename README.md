# 妙妙订阅 (MMWXSubs)

独立的 iOS App：轻量管理多个妙妙屋（MiaoMiaoWu X）账号的订阅链接。

- 账号分组：添加/编辑/删除/排序账号，每个账号下多条订阅，支持搜索。
- 订阅：添加/编辑/删除/排序，批量粘贴导入（名字+链接或纯链接），剪贴板导入。
- 刷新：手动刷新流量（已用/总量）、到期时间、节点数。刷新全部只发 HEAD 读响应头，单条刷新才拉正文数节点；不自动刷新，避免触发订阅设备/IP 限制。
- 复制：原始链接，以及 t=v2ray（圈X解析器）/ t=qx / t=clash / t=surge / t=loon / t=shadowrocket 变体，名字+链接。
- 数据：链接只存本机钥匙串；可导出/导入 JSON 备份（备份包含完整链接，相当于凭证，勿外发）。
- 注意：妙妙屋 t=auto 返回整份配置，圈X「引用资源-节点」要用 t=v2ray 并打开资源解析器。

构建：GitHub Actions（macos-latest + XcodeGen）产出未签名 IPA，自行签名侧载。iOS 17+，bundle id com.sry.mmwxsubs。
