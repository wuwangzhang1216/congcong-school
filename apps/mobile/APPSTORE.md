# 聪聪学堂 iOS 上架准备

**版本 `1.0 (6)` 已成功上传。** Apple 于 2026-12-22 19:04:51 UTC 开始处理此构建，见 `upload.log`。本次上传的 SDK 提醒不影响此次接收，Apple 提示 2027 年 4 月起需要 iOS 27 SDK 或更高版本。当前状态以 [App Store Connect](https://appstoreconnect.apple.com/apps/6826962612/distribution/ios/version/inflight) 为准。

### Apple 审核记录

[1.0 (6) 提交详情](https://appstoreconnect.apple.com/apps/6826962612/distribution/reviewsubmissions/details/8941012c-28a7-4153-b451-95e5323e5651) 显示 2026-12-22 14:30 提交，提交时状态为 Waiting for Review。审核通过后自动发布，免费，提交时覆盖中国大陆以外的 174 个地区。随后已将中国大陆加入发行范围，共 175 个地区。大陆显示 Available on App Release，实际可用性待审核与合规确认。[合规页](https://appstoreconnect.apple.com/apps/6826962612/distribution/compliance) 显示中国大陆安全评估与 AIGC 服务声明均为 Active（2026-12-22）。ICP 备案号栏未设置。年龄分级问卷更新后，后台显示的全球分级为 9+，部分地区另有分级。iPhone 中屏和 iPad 13 英寸各使用 5 张新截图，大屏 iPhone 等使用 Apple 自动适配。三套原生分辨率截图均保留在本地。

## 本次交付

支持 iOS 17 及以上。iPhone 使用竖屏和底部导航。iPad 支持横竖屏，宽窗口显示侧栏，缩窄窗口后切换为底部导航。新用户选择一年级上册数学、设置每日目标并跳过提醒，即可进入首课。返回学习页后可从地图继续练习，也可从左上角切换课本。

在一年级修订版数学的开场活动中，可以直接点选楼层，再点「检查答案」。部分数学题支持点数、移动珠子、拖动数轴或拼图。点选和直接输入也能完成对应操作。宽屏 iPad 并排显示题干和作答区，使用辅助功能大字体时恢复单列。

当天有到期错题时，地图会在当前课本中优先选择掌握程度低、错题集中的知识点。专项练习每轮最多 5 题，复习不扣红心。课程结算页可以回到路线，有可学的下一课且红心足够时也可以直接进入。

原版和 11 套装扮均适配眨眼、挥手、看向选项、答题和庆祝动作。朗读时口型跟随本地播放器的音量变化，无需麦克风。打开「减少动态效果」后，聪聪以静态姿势表达反馈。音效、朗读、自动朗读与触感可单独设置。

### 下载管理

从「学习」左上角切换课本、「我的」或「设置」打开「下载管理」。可以搜索年级、学科、书名，按「全部」「任务」「已下载」筛选。目录来自安装包，整册内容按需下载。内置两版一年级上册数学可先练习，点「补全」获取整册音频。已下载列表仅显示资料与音频齐全的课本。

下载按本排队，每次依次获取一本书的课本包和音频包，校验并解压后安装。关闭管理页仍可在 App 内继续下载。强制退出后，未完成的项目会提示重试，需要重新下载。当前未采用后台传输或断点续传。移除普通下载会保留学习记录、错题及其他课本仍引用的音频。内置两版以及补全的配套音频不提供移除按钮。

本机构建产物位于 Git 忽略的 `dist/ios/1.0-6/`。请保留签名资料、构建日志和审核联系人信息的私密性。

| 文件或目录 | 用途 |
| --- | --- |
| `CongcongSchool-1.0-6-app-store.ipa` | 与上传构建同一归档的本地分发包 |
| `DISTRIBUTION-VERIFICATION.json` | 本地签名与分发校验记录 |
| `screenshots/iphone/`、`screenshots/iphone-medium/`、`screenshots/ipad/` | 三套原生商店截图，涵盖学习地图、答题、结算、商店和个人页 |

[简体中文商店文案与审核说明](app-store-metadata.zh-Hans.json) 已按新流程更新。截图由 `StoreListingScreenshotTests` 在模拟器中采集。项目中的旧版 UX 图库仅供历史对照。

### 签名与本地验证

- 主 App 使用 `com.wuwangzhang1216.congcongschool`，小组件使用 `com.wuwangzhang1216.congcongschool.widget`。
- 二者共用 `group.com.wuwangzhang1216.congcongschool`。主 App 使用 iCloud 键值存储。团队 `46KF5Z549N` 通过构建参数指定。
- 构建 6 的 232 项单元测试通过，覆盖资源目录、安装冲突、升级及移除时保留共享音频和学习记录。两种 iPhone 与 iPad 模拟器均通过管理页入口、搜索和恢复列表测试。实网测试在 iPad 上下载修订版数学音频、取消第二册排队、关闭管理页后重进，在 iPhone 上下载语文课本并重启 App，确认全文朗读按钮可用。日志位于 `mediumrecheck.log`、`phonefinal.log`、`padrecheck.log`、`ipad.log` 和 `iphone.log`。
- 上一构建 5 的单元测试 231 项通过。iPhone 17 Pro Max、iPhone SE 和 iPad Pro 13 英寸模拟器共通过 33 次界面测试，含重复机型覆盖。验证了选楼层、点数撤销、拖动数轴、分珠与拼图、课本专项复习、结算直达下一课、朗读开关与音量采样、换装、判题反馈、大字体和横竖屏。日志为 `fullphone.log`、`fullse.log`、`fullpad.log` 和 `touchpad.log`。尚未在实体设备验收扬声器、触感和麦克风。
- 如果打包时系统与 Homebrew 的 rsync 冲突，可仅对本次导出使用 `env PATH=/usr/bin:/bin:/usr/sbin:/sbin /usr/bin/xcodebuild`。分发方式为 `app-store-connect`，本机导出使用 `destination=export`。

[聪聪角色图集](ARTWORK.md) 包含原版和 11 个装扮。每套均有挥手、思考、庆祝和答错四个姿势。核验脚本会在导出的 IPA 中检查 48 张透明背景角色图、修订版的 167 个离线 AAC 文件、签名、设备支持、基础资源、隐私清单以及三套截图。可从仓库根目录运行以下命令复核本地文件。

```sh
out=dist/ios/1.0-6
/usr/bin/python3 scripts/checks/ios-distribution.py "$out/CongcongSchool-1.0-6-app-store.ipa" \
  "$out/screenshots/iphone" "$out/screenshots/ipad" --medium "$out/screenshots/iphone-medium" --version 1.0 --build 6
```

### 内容与隐私

已提交的构建 6 使用 `v1.7.0-ios-resources`，目录包含 58 册。合并后的源码已同步 `v1.8.3-ios-resources` 的 85 册目录，需后续构建才能交付新版内置目录。随应用提供的是一年级上册数学旧版和修订版的基础练习数据及首课音频，另含修订版起始活动的全部 4 课音频。其余教材、故事、配图和完整音频通过 GitHub Releases 按需下载，完成后可离线使用。课本库会显示下载状态，可在其中补齐音频。

[公开隐私政策](https://d3nmsqi4n72idj.cloudfront.net/ios-privacy.html) 与应用内「我的 → 设置 → 隐私政策与数据说明」共用 `ChinaTextbookStudy/Resources/privacy-policy.json`。修改后从仓库根目录运行 `python3 scripts/media/build-ios-privacy.py` 生成网页。

学习存档保存在本机，系统 iCloud 可用时可同步到使用者自己的账户。重置本机进度不会删除 iCloud 副本或已分享的文件。跟读录音在离开阅读页时删除。首次申请麦克风和通知权限、外部分享及打开外部隐私页面前需家长确认。确认过程不采集年龄或身份。

下载服务会收到请求所需的 IP 地址和 HTTP 信息。下载请求不附带学习记录或录音。`PrivacyInfo.xcprivacy` 声明无追踪、无收集数据类型，并说明 UserDefaults 和文件时间戳的用途。

## 验证清单

- [ ] 打开应用记录，核对版本、最新构建号和协议状态。如有待签条款，由账户持有人审阅处理。
- [ ] 复核定价、发行地区、分类、分级问卷和内容授权凭据，确认授权覆盖所选地区及所用教材、故事、插图和音频。
- [ ] 核对隐私申报、出口合规、审核联系人、支持页及隐私政策链接。更新简体中文文案、审核说明和三套截图，确认显示顺序与当前版本一致。
- [x] 上传构建 6，确认 Apple 开始处理。
- [x] 构建 6 已处理完成并可选，上传时的 SDK 提醒见上文。
- [ ] 用 iPhone 和 iPad 真机验收首课、资源下载与断网重开、播放与跟读、拒绝权限、提醒、分享、iCloud 恢复和小组件。另测 iPad 横竖屏及分屏切换时的答题状态。
- [x] 选用构建 6 并提交审核，确认进入等待审核状态。

## 历史记录

以下信息来自 `1.0 (4)` 的准备记录，本次未重新验证。

- 2026 年 10 月 25 日建立应用记录，Apple ID 为 `6826962612`。次日 03:58:32 UTC 上传构建 4 后，Apple 返回正在处理。旧版 iPhone 和 iPad 截图各上传了 4 张。当时仍有服务条款待确认，未记录处理完成、提交审核或公开上架。
- 主分类为教育，次分类为参考，定价免费。首发范围曾配置为中国大陆以外的 174 个地区，不自动加入新地区。审核联系人曾保存于商店后台。
- 发布方曾确认教材课文、故事和配图属于自有、公版或已有授权。旧问卷如实披露了文学、历史课文中少量战争、武器和烟酒描写。当时 Apple 计算的全球分级为 13+，部分地区另有分级。此前希望采用的 7+ 未获确认。新版本按实际内容复核，以后台结果为准。
- 当时的 App Privacy 申报为 Data Not Collected。提交前须结合资源下载、iCloud 和用户主动分享等实际数据流复查。

可对照 Apple 的[提交流程](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-app/)、[审核指南](https://developer.apple.com/app-store/review/guidelines/)、[隐私说明](https://developer.apple.com/app-store/app-privacy-details/)和[截图规格](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications)逐项检查。
