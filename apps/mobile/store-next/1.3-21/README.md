# 聪聪学堂 1.3（21）发行检查

[Apple 审核回执](https://appstoreconnect.apple.com/apps/6826962612/distribution/reviewsubmissions/details/eb9099b2-746b-4ec4-8af5-3e94885e5dab) · 提交后回读为 `WAITING_FOR_REVIEW`。审核通过后自动发布。此页记录提交时的状态。

## 发行包

- 对应[客户端代码 cb2da91](https://github.com/wuwangzhang1216/congcong-school/commit/cb2da91a7749ff6ab48e3ab9416340bd2f2dabf1)，主程序和 WidgetKit 扩展均为 1.3（21），支持 iPhone 和 iPad。签名、权限、隐私清单及应用内资源通过检查。商店分发 IPA 为 59.0 MB。Apple 对 iPhone 14 Pro Max 的记录为下载 40.3 MB、安装 46.1 MB。
- 97 册全部按需下载，首装提供书目、通用素材及 18 道动手数学练习。应用内的下载清单与 [v1.9.7](https://github.com/wuwangzhang1216/congcong-school/releases/tag/v1.9.7-ios-resources) 一致，继续支持 v1.9.5 和 v1.9.6 的基础配音。
- 发行记录只保留必要的公开字段。签名包、测试数据、设备标识和审核联系人均不进入仓库。

## 验收

- iPhone 14 Pro Max 从 1.1（20）覆盖安装。原四册文件清单一致，进度和偏好设置摘要相同。真机下载二年级数学上册后，关闭应用，以调试参数阻断教材请求和商店查询，重新打开、答题、判分并进入第二题。未下载的科学课本显示联网重试。
- 411 项单元和集成测试、1 项浅色与深色离线入口界面测试、2 项真机测试通过。
- 保留简体中文商店三组各 10 张截图、iPhone 和 iPad 各 1 个预览。更新了[介绍及新版说明](zh-Hans.json)，审核说明同步更新离线体验和选书下载步骤。
