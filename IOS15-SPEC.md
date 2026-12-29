# muse-switcher iOS 15 降级规格

目标：把 ios/ 的部署目标从 17.0 降到 15.0，功能尽量保留，最终能在 GitHub Actions macOS runner 上无签名编译出 IPA，巨魔安装到 iOS 15.8。

## 范围
- 只改 ios/ 目录。保留 LICENSE 与原作者署名。
- 新增 .github/workflows/ios15-build.yml：macos-14 runner，xcodebuild -sdk iphoneos CODE_SIGNING_ALLOWED=NO 构建 ios/MuseSwitcher.xcodeproj，产物打包 Payload/*.app 为 MuseSwitcher-ios15-unsigned.ipa 并 upload-artifact。

## 降级要点（已知）
1. project.pbxproj 全部 IPHONEOS_DEPLOYMENT_TARGET = 15.0。
2. NavigationStack：空包装的换 NavigationView；path 驱动的 2 处（ContentView.swift、GroupChatsView.swift）改为 NavigationView + 隐藏 NavigationLink(isActive:) 绑定选中 UUID，保留原有 selection 同步语义与注释意图。navigationDestination 删除。
3. onChange 双参数（15 处）改单参数旧写法。
4. ContentUnavailableView、presentationDetents、Grid/Layout、toolbarBackground、scrollContentBackground、fontDesign 等 iOS16/17 API：#available 包裹或旧写法替代，保持视觉接近。
5. PhotosPicker（iOS16）换 PHPickerViewController 的 UIViewControllerRepresentable 包装，保持原有回调语义。
6. WKWebsiteDataStore(forIdentifier:)（iOS17，WebViewManager.swift 多处）是多账号隔离核心，iOS15 无此 API。替代方案 CookieVault：
   - 所有账号共用 WKWebsiteDataStore.default()；
   - 每账号一份 cookie 快照文件（Codable 序列化 HTTPCookie 属性，存 Application Support/cookie-vault/<uuid>.json）；
   - 切换账号时：保存当前账号 cookie 快照 → 清空 default store 的 cookie → 注入目标账号快照 → reload；
   - 删除账号时删快照并清 cookie；
   - 已知限制写进代码注释：localStorage/IndexedDB 不隔离。
   - WebViewManager 对外接口尽量不变，调用方少改。
7. proxyConfigurations（WKWebsiteDataStore iOS17+）等其它新 API：#available 降级为无代理并注释。
8. 其它编译错误逐个修，原则：行为等价 > 视觉等价 > 砍功能（砍功能必须在报告里列明）。

## 约束
- 不安装系统包、不联网下载依赖（仓库已克隆）。
- 本地无 Xcode，无法编译验证；靠代码审查自查 Swift 语法与 iOS15 API 可用性，逐文件 grep 检查残留的 iOS16/17 API（NavigationStack、navigationDestination、ContentUnavailableView、PhotosPicker、presentationDetents、forIdentifier、proxyConfigurations、双参 onChange）。
- 完成后报告：改了哪些文件、每类替换的做法、砍掉/降级的功能清单、grep 自查结果。
