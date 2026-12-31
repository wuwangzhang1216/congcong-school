![聪聪学堂 · 把小学课本装进 iPhone 和 iPad](docs/showcase/ios/banner.webp)

<p align="center">
  <strong><a href="https://apps.apple.com/cn/app/id6826962612">App Store 下载</a></strong> &nbsp;·&nbsp; <a href="https://d3nmsqi4n72idj.cloudfront.net/">网页版</a> &nbsp;·&nbsp; <a href="#从源码运行-ios-版">iOS 构建</a>
</p>

**聪聪学堂**是一款面向小学生的免费学习应用。选好课本，就能跟着熊猫聪聪练数学、读语文、学英语、探索科学。无需注册，没有广告。即使家里网络不稳定，也可以在 iPhone 或 iPad 上下载课本，离线学完一整册。

支持 iOS / iPadOS 17 及以上。[代码采用 MIT 许可](LICENSE)，[AI 学习资料仅限非商业使用](CONTENT-LICENSE.md)。

> **App Store 1.2 已上线**（2026 年 12 月 30 日，北京时间）。新增三年级上册北师大版数学、沪教版英语，书架共 [97 册](#教材与语音)。答题时可以听到鼓励，桌面和锁屏小组件可以查看连胜天数。下图为开发版模拟器截图。

## 在 iPhone 上学第一课

选一年级数学上册修订版，第一课是「在校园里找数学」。教学楼有四层，教室在二楼。孩子可以从下往上数，直接点亮教室所在的楼层，再点「检查答案」。没听清题目，可以点喇叭重听，或点小乌龟慢速听一遍。

![聪聪搭起一座积木教学楼，两台 iPhone 展示点选楼层和动手数学练习](docs/showcase/ios/math.webp)

**答错了，还有机会再试。** 普通课会先给出解析，最多隔两题再让孩子试一次。结算页把首次答对和后来订正的题数分开显示。中途点「保存并退出」，下次从学习地图继续。

<details>
<summary>看一遍从答错到订正的过程</summary>

| 第一次点了三楼 | 再试时点对了二楼 | 首次答对 5 题，订正 1 题 |
| :---: | :---: | :---: |
| ![三楼标错，二楼标对，提示再练两题后回来](docs/showcase/ios/screens/first-error.webp) | ![重练时选中二楼，出现这次做对了的反馈](docs/showcase/ios/screens/corrected.webp) | ![结算页可复习今天的错题或开始下一课](docs/showcase/ios/screens/result.webp) |

课后复习不扣红心。当天有到期错题时，学习地图会从当前课本中挑出最多 5 题，组成一轮专项练习。

</details>

一年级数学首页还有「**动手数学**」。给苹果逐个编号，帮兔子和萝卜配对，再给小猫分碗。共 18 道离线图题，每组六题，做完可以只重练本轮错题，不扣红心，也不影响课内成绩。

## 听一首诗，读一个故事

下载统编版语文一年级上册，在「课文听读」里找《咏鹅》。可以整首听，也可以点一句反复听，再录下自己的声音回放。换到「课外故事」，读完《门口的小伞》，接着做几道阅读理解题。

![两台 iPhone 分别打开《咏鹅》的逐句听读和《门口的小伞》的插画故事，聪聪在池塘边给白鹅读书](docs/showcase/ios/reading.webp)

课堂练习、故事理解、错题复习和跳级测试都支持自动读题。遇到标点题，可以把标点放回原句里读一读。学英语时，还能听发音配对、用字母拼单词。[查看互动题示例](docs/showcase/ios/README.md#互动题示例)

跟读录音只在本机临时保存，离开阅读页就会删除。不开麦克风也能听课文。学习进度保存在设备上，iCloud 可用时可以通过自己的 Apple 账户恢复存档。[查看 iOS 隐私说明](https://d3nmsqi4n72idj.cloudfront.net/ios-privacy.html)

## 在 iPad 上看学习地图

宽屏时，左边选年级，中间沿着地图找下一课，右边看今天的任务和本周进度。缩窄窗口后，导航会移到底部。学完一课获得的宝石可以用来给聪聪换装，试穿时可以先看看它挥手和庆祝的样子。

![iPad 横屏学习页，课本导航、单元地图、每日任务和本周报告并排显示](docs/showcase/ios/ipad.webp)

[查看 iPhone 和 iPad 截图](docs/showcase/ios/README.md) · [聪聪的 12 套造型](apps/mobile/ARTWORK.md)

## 教材与语音

[1.3（21）已提交审核](apps/mobile/store-next/1.3-21/README.md)。Apple 对 iPhone 14 Pro Max 的统计显示，首装下载量由 1.2 的 1,636.2 MB 降至 40.3 MB。教材单独下载，实际大小因机型和选书而异。

商店版 1.2 随包提供四册教材。开发版改为 **97 册全部按需下载**，首次安装只带书目、通用素材和 18 道离线数感练习。选书时可查看下载大小，下载后可以离线学习。可在「我的 → 下载管理」单独移除任意一册，学习记录和错题会保留。

| 学科 | 六三制 | 五四制 | 册数 |
| --- | --- | --- | ---: |
| 数学 | 人教版，一至六年级，另有北师大版三上 | 青岛版，一至五年级 | 32 |
| 语文 | 统编版，一至六年级 | 一至五年级专题练习 | 25 |
| 英语 | 人教版 PEP，三至六年级，另有精通版五上和沪教版三上 | 鲁科版，三至五年级 | 17 |
| 科学 | 教科版，一至六年级 | 青岛版，一至五年级 | 23 |

[新增三年级上册两册教材](docs/grade-three-editions.md)，含 504 道课堂练习与挑战题、80 篇故事和 640 道阅读理解题。

全书架 **97 册**，其中六三制 61 册、五四制 36 册，包含 14 册兼容旧版。5,223 节常规课有 32,498 道练习，740 组单元挑战有 7,566 道题。另有 3,404 篇阅读故事、27,048 道阅读理解题。全部练习合计 67,112 道，跨教材复用的内容按册统计。

开发版使用 [v1.9.7 资源](https://github.com/wuwangzhang1216/congcong-school/releases/tag/v1.9.7-ios-resources)和[逐册下载清单](apps/mobile/ChinaTextbookStudy/Resources/ondemand-manifest.json)。新版数据包包含该册教材、插图、勘误、新增配音和提示音频，基础录音沿用 v1.9.5 和 v1.9.6。安装前会校验两份文件的 SHA-256 和录音引用。旧版资源地址保留。

旧版 [v1.9.3 教材与语音包](https://github.com/wuwangzhang1216/congcong-school/releases/tag/v1.9.3-ios-resources) 覆盖 95 册教材。按生成记录，35,285 道练习标记为改写，4,275 道标记为保留。选择题占比从约 47% 降至约 27%。全部 39,560 道题的题干、选项与解析均有配音。[查看验收明细](docs/ios-resources-v1.9.3.md) · [查看逐册统计](docs/ios-resources-v1.9.3.csv)

新版题库按题干重新比对，发现 v1.9.3 中另有 4,003 道标记为改写的练习仍沿用最初的题干。两组共 8,278 道已用 Luna High 重新出题并配音，保留原题目 ID。配对与排序在这批题中由 132 道增至 3,188 道。[查看 24 道新旧题对照](docs/luna-stems-8278.md)

[下载 v1.9.6 逐册目录（JSON）](https://github.com/wuwangzhang1216/congcong-school/releases/download/v1.9.6-ios-resources/seed-index.json) · [五四制教材来源](docs/five-four-2026-10-27/README.md) · [五四制语文与精通英语补充说明](docs/local-content-2026-12-22.md)

## 从源码运行 iOS 版

原生客户端用 SwiftUI 开发，需要 macOS、Xcode 16+ 和 [XcodeGen](https://github.com/yonaskolb/XcodeGen)。下面用 Homebrew 安装 XcodeGen。首次构建需要联网获取 ZIPFoundation，日常构建无需恢复旧版全库配音。

```sh
git clone https://github.com/wuwangzhang1216/congcong-school.git
cd congcong-school/apps/mobile
brew install xcodegen
xcodegen generate
open ChinaTextbookStudy.xcodeproj
```

在 Xcode 中选择 `ChinaTextbookStudy` 和一个 iPhone 或 iPad 模拟器，按 **⌘R** 运行，按 **⌘U** 测试。首次打开选择教材，设好每日目标后，点击下载所选课本。未联网时可以先用数感练习。

直接安装请用 [App Store](https://apps.apple.com/cn/app/id6826962612)。GitHub 上的 `v1.9.7-ios-resources` 是新版教材和语音资源版本号，分册压缩包供 App 按需下载。另见[商店构建与验证记录](apps/mobile/APPSTORE.md)。

<details>
<summary>开发入口与测试</summary>

- [原生界面](apps/mobile/ChinaTextbookStudy/Features)包含学习地图、课堂、听读、故事、错题本和商店。[判分与复习逻辑](apps/mobile/ChinaTextbookStudy/Domain)对应 Web 端的[共享逻辑](packages/core)。
- [资源服务](apps/mobile/ChinaTextbookStudy/Services)负责分册下载、离线校验和 AAC 播放。工程由 [project.yml](apps/mobile/project.yml) 生成。
- [单元测试](apps/mobile/ChinaTextbookStudyTests)覆盖判分和资源升级。[界面测试](apps/mobile/ChinaTextbookStudyUITests)覆盖选书、答题、复习和结算。
- 从源码构建时，可查看[当前分支内置的教材目录](apps/mobile/ChinaTextbookStudy/Resources/seed-index.json)，确认该版本包含哪些课本。

</details>

## 网页版与本地部署

用电脑或手机浏览器[打开聪聪学堂](https://d3nmsqi4n72idj.cloudfront.net/)，无需安装。可以给多个孩子分别建立档案。进度保存在当前浏览器，换设备或清理浏览器数据前请先导出备份。跟读录音需要 HTTPS 或 localhost，并需允许使用麦克风。

[Web v1.9.0 安装与升级](docs/releases/v1.9.0.md) · [下载 Web 资源](https://github.com/wuwangzhang1216/congcong-school/releases/tag/v1.9.0) · [Android 在线客户端](docs/android.md)

<details>
<summary>用 Docker 在本机运行或升级</summary>

安装 Docker Desktop，或 Docker Engine 和 Compose。首次构建会联网下载完整资源，建议预留至少 100 GB。以下命令在仓库根目录执行。

```sh
docker compose build --build-arg ASSETS_RELEASE=v1.9.0
docker compose up -d --no-build --wait --wait-timeout 120
docker compose ps
```

打开 [localhost:8080](http://localhost:8080)。升级前备份自定义修改和学习档案，沿用原项目名、配置和访问地址。详见 [Docker 升级与健康检查](docs/docker.md#从旧版升级)。

</details>

<details>
<summary>直接运行静态站，或开发 Web 端</summary>

**静态站**需要 Python 3.9 或以上。在仓库根目录执行以下命令，完成后打开 [localhost:8080](http://localhost:8080)。

```sh
python3 scripts/install-release.py --tag v1.9.0 --mode static --root ./school
python3 -m http.server 8080 --directory ./school
```

**开发 Web 端**需要 Node.js 20+、Python 3.9+ 和带 `libmp3lame` 的 FFmpeg。首次完整安装建议预留至少 80 GB。已有本地改动请先备份，可给安装命令加 `--dry-run` 查看下载量。

```sh
python3 scripts/install-release.py --tag v1.9.0
npm ci
npm run dev
```

Windows 可将 `python3` 换成 `py -3`。访问 [localhost:3000](http://localhost:3000)。运行 `npm run type-check` 检查类型，`npm test` 测试共享逻辑，`npm run build` 导出静态网站到 `apps/web/out/`。另见 [AWS 部署说明](docs/aws-web-deployment.md)。

</details>

## 参与和反馈

练习、解析和故事由 AI 辅助制作，尚未完成教师逐题审校。发现题目、读音或教材版本有误，欢迎[提交 Issue](https://github.com/wuwangzhang1216/congcong-school/issues/new)。请附上**学科、年级、上下册、教材版本、课名和具体问题**。截图请遮住孩子的姓名，勿上传录音或完整学习存档。也欢迎提交修复或测试用例。

## 资料来源与许可

- **软件代码**采用 [MIT 许可](LICENSE)。
- **AI 学习资料**允许个人学习、家庭辅导和非商业教学，禁止商用。分享时请注明来源「聪聪学堂」，保留署名和[资料使用许可](CONTENT-LICENSE.md)，并标明所作修改。
- **第三方教材**的课文、原页及其他素材归各自权利人所有。部分教材结构参考 [TapXWorld/ChinaTextbook](https://github.com/TapXWorld/ChinaTextbook)。权利人可通过[项目反馈页](https://github.com/wuwangzhang1216/congcong-school/issues)联系我们。
