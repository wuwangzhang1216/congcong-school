# iOS 离线配音

中文使用 zh-CN-XiaoxiaoNeural，英语使用 en-US-AnaNeural。两者均通过 Edge TTS 生成，语速为 -5%。整句按主语言配音，中文讲解中出现英文单词时保留同一说话人。独立的英文题、选项和英语课文用 Ana。拼音、数学单位以及数字选项需要结合学科与题目判断。

常规 iOS 构建只读取通用素材、Starter 与书目。SchoolVoices 和 VoiceCorrections 均为制作分包的输入。生成录音仅发生在备课机器上。学习者的答案、设置和录音都不会发给合成服务。

## 从教材重建

先按 [历史配音核验说明](audit_README.md) 校对发行资源，保留审核输出。以下命令从项目根目录运行。在本次环境中使用带有 edge-tts 7.4.3、av 19.1.0、numpy 2.6.0 的 Python 环境。完整解码工具还依赖本机 FFmpeg 开发库和 pkg-config。若增量生成后核验报告失败，应先查看失败文本的实际朗读语义，重新生成后再打包。

~~~sh
set -eu
p=.venv-luna/bin/python
src=scripts/tts/ios17
bash "$src/extract.sh"
"$p" "$src/plan.py" generated
"$p" "$src/audit_coverage.py"
"$p" "$src/synthesize.py" generated existing extra fixes entities
"$p" "$src/pack.py"
"$p" "$src/verify.py"
bash "$src/check_swift.sh"
~~~

- extract.sh 编译实际 Swift 题目模型、开场和提示逻辑，从已应用教材修订的文档生成清单。
- 合成缓存由供应方、语音、语速和口播稿共同确定。批量语音要能按句子边界和停顿完整切分，否则拆成较小批次或逐条重试。可以通过 EDGE_WORKERS 和 EDGE_RPS 限制并发和请求速率。
- 语音索引按文档内容摘要、字段位置及原音频引用精确修订。同一路径在不同语境中使用不同声线时不做全局替换。用户的原始教材与学习记录保持原样。
- pack.py 只收录最终清单需要的音频。预览包只能写入 dist/ios-audio17/preview。正式打包前检查教材数、口播数和字段数，分卷限制为 88 MiB。发行检查会拒绝未完成的索引、旧分卷以及摘要不匹配的文件。
- verify.py 逐条核对偏移、大小及摘要，完整解码 AAC，检查峰值、时长和缺失引用。check_swift.sh 遍历课程、故事与课文，使用正式代码应用修订、解码数据，并核对显式及自动语言选择。
- 对下载缓存，仅当全部引用都能改用同一录音、原文件摘要吻合、替代文件校验通过时才回收。测试启动禁用这一步。出现损坏时应修复资源，不调用 iOS 系统语音填补空缺。

## 验收安全

用 -uitest 启动独立测试学员。测试重启续学时，两次启动均需传入相同的 -uitest-session UUID。普通 UI 测试不应开启 CSTF_ENABLE_DEVICE_EFFECTS。真实设备的设置恢复用例默认跳过，仅在用户授权恢复音效时运行。诊断录制视图与麦克风权限无关，正式工程不含验收录制入口。

## 已发行教材的增量纠音

主目录 SchoolVoices 继续与 v1.9.6 资源锁定文件匹配。VoiceCorrections 是制作新版逐册资源的补充目录，包含新增录音、按文档摘要合并后的完整音频映射、两处解析的原文和新文。新包合并修订，旧版分包保持原样。只有文档摘要、字段位置、原音频地址和待改的原解析全部匹配，才会显示修改后的解析。语音合成专用的同音字不能写入屏幕文本。

沿用上节完整教材核验生成的 input、audit、generated.plan 和各类校订计划。在同一批数据上构建并验证修订，需保留旧计划以检查真实使用的口播。

~~~sh
set -eu
src=scripts/tts/ios17
p=.venv-luna/bin/python
"$p" -m unittest discover -s "$src" -p test_reading_rules.py
"$p" "$src/reading_patch.py" plan
"$p" "$src/synthesize.py" reading
"$p" "$src/reading_patch.py" build
"$p" "$src/check_explanations.py" --ios
bash "$src/check_swift.sh" "$PWD/apps/mobile/ChinaTextbookStudy/Resources/VoiceCorrections"
~~~

编译前请在 apps/mobile 运行 xcodegen generate。检查 reading.plan 中的 before、spoken 和 display，抽听多音字、减法、负数、变量与分数。对于新编教材，还应独立检查新数据中的解析，不要直接把历史修订套到内容不同的题目上。

## 制作按需下载包

在仓库根目录运行。准备 v1.9.5 的 95 册原始资源到 `dist/ios-sync/v1.9.5-ios-resources/packs`，v1.9.6 两册到 `dist/release196/assets`，并恢复原版配音库、校订库与历史 ZIP。仅重建分包时需要这些文件。

```sh
bash scripts/tts/ios17/extract.sh
python3 scripts/tts/ios17/on_demand.py
python3 scripts/tts/ios17/check_on_demand.py
```

`dist/ondemand/assets` 包含新版数据 ZIP、许可、清单和校验文件。每册数据包在 `data/` 下提供修订后的教材及插图，在 `audio/` 下补充录音。播放动态提示时按主语言与 NFC 规范化、合并空白后的原文查找 SHA-256 文件名。每册 `prompts.json` 用于完整性校验和跨册删除保护。旧音频包保持原始 SHA-256，仅安装新教材实际引用的文件。

生成后核对 Starter、ondemand-manifest.json 和校验输出。对外发布前需在新版本路径验证清单、两份 ZIP、下载失败重试和离线播放。已公开版本的资源不得覆盖。

在 macOS 上执行 `bash scripts/tts/ios17/test_on_demand.sh` 可启动仅监听本机的资源服务，用新建的临时 iPhone 14 Pro Max 模拟器跑单元测试和离线入口界面测试。脚本结束时会删除本次新建的模拟器。
