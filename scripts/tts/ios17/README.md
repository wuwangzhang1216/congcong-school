# iOS 离线配音

中文使用 zh-CN-XiaoxiaoNeural，英语使用 en-US-AnaNeural。两者均通过 Edge TTS 生成，语速为 -5%。整句按主语言配音，中文讲解中出现英文单词时保留同一说话人。独立的英文题、选项和英语课文用 Ana。拼音、数学单位以及数字选项需要结合学科与题目判断。

常规 iOS 构建只读取应用内的 SchoolVoices 文件夹。生成录音仅发生在备课机器上。学习者的答案、设置和录音都不会发给合成服务。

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
