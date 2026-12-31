# Luna 课堂练习与课外阅读

## 四科分级阅读

阅读任务以 v1.9.4 本地候选包为基础。95 册各自使用本册课程纲要、课时概念、常见误区和可用的课文片段。每册至少 32 篇，每单元至少 4 篇。一二年级每篇 6 题，三四年级 8 题，五六年级 10 题。英语按教材从三年级开始。正文长度、词汇要求、推理难度和题型限制见 reading_plan.py。课文听读与课堂练习保持原样。

从项目根目录执行以下离线检查。

```sh
.venv-luna/bin/python scripts/quiz/luna/reading_status.py
.venv-luna/bin/python scripts/quiz/luna/reading_stage.py --preview
.venv-luna/bin/python scripts/quiz/luna/reading_sample.py
.venv-luna/bin/python -m unittest discover -s scripts/quiz/luna -p 'test_*.py'
```

- 工作目录为 dist/luna-high/standard/reading-v1。阅读进度.md 按年级汇总已生成与整篇配音数量。四科分级阅读试听.html 内嵌 22 篇正文音频、练习和原文依据。preview 是中间检查文件，可能没有配齐音频。
- reading_plan.py 固定课程清单。reading_run.py sample、all 和 repair 才会提交普通 API 请求，最多 64 个在途。reading_finish.py 负责检查首轮、调用 repair、等待完整配音并创建本地候选包，加 --devices 指定模拟器 ID 还能执行独立副本的 iOS 测试。运行时保留同一份 standard.sqlite、旧账本和 responses 回执。请勿重建账本。
- reading_budget.py 仅释放与旧账本匹配、已取消且零用量的 Batch 预留。项目累计限制为 98 美元，阅读任务自身的额外限制为 30 美元。按最大输出预留并在收到用量后结算。状态不明的调用保留预留，禁止重放。reading_extra.py 可用同单元独立拓展任务替代缺失的位置，单独记录原始调用与新任务。
- reading_edge.py 从账本增量读取已返回的内容，检查正文、题型、证据句和判分格式，按朗读文本和音色复用文件。遇到缺失时调用 Edge，验证录音并预转 AAC。VOICED 表示完整音频已就绪，STAGED 表示 v1.9.5-ios-resources 已通过本地资源检查。测试结果在 qa-bundle.json。各步骤均不自动改动线上资源或发布 App。
- 暂停新增生成请求可在工作目录创建 STOP，暂停配音使用 STOP-EDGE。恢复前检查进程、日志、原始回执与保留预算。只对明确未发送的队列继续派发。旧版 Batch 队列保持暂停。

## v1.9.3 题干未变的 8,278 道练习

按最初的请求清单与已发布的 v1.9.3 逐个题位对照。4,275 道标记为保留，4,003 道标记为改写但题干相同。其余 31,282 道的内容和配音固定。本轮保留 18 道数感工坊的图片参数、选项和正确答案，重新编写提示和问题。

在仓库根目录可离线查看本轮进度及抽样对照。

```sh
.venv-luna/bin/python scripts/quiz/luna/stem_status.py
.venv-luna/bin/python scripts/quiz/luna/stem_status.py --sample
```

- 计划与运行记录保存在 `dist/luna-high/standard/stems-v194/`。题位按册、课、课内序号定位，用原题 ID 二次核对。抽样每个学科 6 道，分别从主体字段有改动和无改动两组各取 3 道。
- `stem_plan.py` 只编译离线计划。`stem_run.py --run` 使用 Luna High 普通 API，64 并发，严格 JSON，动作只允许改写。所有收费请求共用原始 standard.sqlite 账本和原项目上限。回包不明的请求会冻结并保留预留金额。
- `stem_finish.py --follow` 在首轮全部收到回包后只为缺位出新题。按原题位重新映射，已入库题目不重发。固定格式检查会过滤旧题干、无解码方式的答案和重复内容，不额外请求模型审核。
- `standard_edge.py --stems` 同步为题干、选项和解析生成配音。`edge-progress.json` 的 complete 表示全配齐的题目数，ready 表示去重后的合格录音数。题面空格、配对操作指引的显示修正及其最终录音单独记入 display-edits.json 和 final-voices.json。
- `stem_stage.py --follow` 在本地构建完整候选包。rewritten.json、coverage.json 和 STAGED 分别代表 8,278 道题位已齐、全库题干核验和 iOS 打包验收。候选包不直接替换已发布版本。上述脚本不发起商店提审。

## 12 月 27 日普通 API 接管

本轮使用 GPT-6 Luna High 和严格 JSON Schema，最多 64 个普通请求同时在途。停用独立盲答和二次模型审核。旧版队列、到期重发器与自动发布继续由 `dist/luna-high/PAUSE` 暂停。保留旧账本、回执和已发布资源。

- 在仓库根目录运行 .venv-luna/bin/python scripts/quiz/luna/standard_status.py 可离线查看汇总。进度在 dist/luna-high/standard 下。progress.json 记录普通 API 进度和费用，edge-progress.json 区分完整题数与去重片段数，updates/current.json 是本地 iOS 快照。新配音计数不含上轮已有录音的 5,416 个题位。
- standard.py 使用冻结的 roots.json 和 precutover.sqlite 对照生成批次与原有的修题批次。仅对终态清单、输出 ID、失败数和用量匹配的未执行请求开放派发。已返回结果从本地直接读取。复审清单和旧实验不派发。
- 发送前在 standard.sqlite 内按请求 ID 独占预留，发送后有回包才按用量结算。断线、超时、进程中断且没有可恢复回包时保留全额预留并转 held，不自动重试。不要删除数据库、responses、原始清单或取消回执。
- 预算按美元计。旧账本全部预留约 53.3541，额外保留 3 给此前的测试，普通 API 独立上限 35，项目总上限 98。standard_estimate_usd 是按用量估算的普通请求费用，standard_max_including_inflight_usd 按保守费率计入在途及不明状态。两者都不是官方余额。
- standard_edge.py 只读已提交的题位。按文本、语言音色与语速复用音频。新旧队列交替取件。题干、解析与所有选项都能解码才进入 voice-ready.json。standard_ios.py 按题位组装本地增量包，用 Swift 判分代码和资源清单验证快照。无可用结果的题位保留当前底本，查看 skipped 表及快照的 held.json。没有对外发布步骤。
- 暂停本轮请创建 dist/luna-high/standard/STOP 文件，已发出的请求仍然结算。恢复前核实原账本、三个任务的日志、进程和文件锁，再移除 STOP。使用 .venv-luna/bin/python 分别运行该目录下的 standard.py --run、standard_edge.py、standard_ios.py。单独运行 standard.py 不发付费请求。DRAINED 仅表示可发送队列结束，STAGED 仅表示本地快照完成。

### 本次收尾与交付

- 普通 API 首轮完成 3,832 个请求。最后 223 个请求只处理 355 个无法采用的题位和 3 个同课重复题。standard_finish.py 与主队列共用扣费预留和发送记录。不得把历史提交量累加当成最终题目总数。
- 18 个数感工坊题保留专用交互，打包时比较画面参数、选项顺序、原答案和讲解。题面相同时，画面不同的数数、比较及分配练习各计一题。工坊资源与离线教材采用同一套提示和音频。
- standard_ios.py 仅生成本地快照。standard_release.py 按固定计划摘要、前后资源版本号和远端提交核对本地快照。默认只核对文件。显式启用 --activate 时才发布分册资源，并在 193 个公开文件逐项回读成功后切换 iOS 项目。此操作不提交 App Store 构建。
- 每个 MP3 在入包前实际解码。阶段性统计可复用已经解码且文件时间未变的录音。顺序固定为题干、解析、各选项。语音缓存按文字、音色、语速共享，去重片段数与题数含义不同。
- 完成后保留 DRAINED、STAGED、账本、回包与 PAUSE，避免重新派发。只读统计命令可随时运行，不会创建付费任务。

## 历史 Batch 工作流

下文仅供追溯历史任务，本轮请保留 PAUSE。

原始模型输出先进入候选目录。只有按题位通过结构检查和独立盲答、配音齐备且音频解码成功的题目才可进入 iOS 快照。不得直接将原始回包复制到客户端。

## 当前任务

在仓库根目录执行。依赖见 requirements.txt，本机使用 .venv-luna。官方密钥读取优先级为项目 .env.local 的 OPENAI_API_KEY、当前进程环境。使用 OpenAI 官方 Responses API 的严格 json_schema 与 high 推理。每课一请求，参考同册大纲、概念、常见错误、原题和标题匹配到的同册课文节选。资料有缺口时需复核，不视为已取得完整教材。

- 计划与样例在 dist/luna-high/plan.json 和 preview.json。仅以 plan.json 列出的分片为准，历史预演文件不提交。benchmark.json 为四科各一课的同步实测，v1/ 为第一次样本。
- 批次收据和预留额保存在 .git/luna-usage.sqlite。禁止在执行中删除或重置。单个工作区预留上限 $95，包含测试 Batch，另有同步基准的少量开销。输入按请求 UTF-8 字节加 4096 预留，输出按 max_output_tokens，含推理。费率按 2026-12-26 短上下文 Batch 每百万输入 $0.05、输出 $0.25。预留不代表账单，其他项目不在统计内。
- progress.json 是最近一次队列快照，active、pending、complete 和 submitted_questions 只计当前计划。queue.log 含对照实验和正式批次，queue.err 记录异常。各 batch 目录下 audit.json 为费用、类型和问题汇总，candidates.jsonl 为通过机器检查的候选，review.jsonl 为待复核，另保留原始回包和拒收原因。机器检查不证明知识点、口播或答案正确。
- 当前计划的 31 个主分片已提交。主队列每 90 秒、修题每 180 秒检查回执。若 Mac 休眠或离线，云端继续处理，本机恢复联网后再收取结果。
- 用 `touch dist/luna-high/PAUSE` 停止新提交。已经发出的请求会继续执行。恢复前检查账本和进程，移除 PAUSE 后用原启动参数恢复。不要在队列运行中并行启动第二套任务。

## 到期恢复和本轮交付

- 只有 OpenAI 返回 `expired` 才会触发自动重提。按 `custom_id` 对齐成功文件和错误文件，只取 `batch_expired` 且无响应的请求。整批无文件时还须完成与失败计数均为零、总数一致、用量明确为零且没有上游错误。已成功、其他错误、回执不完整或状态不明的请求不会重发。历史试跑不参与重提。
- 每次重提沿用未执行请求已有的最坏情况预留。原文、模型、推理等级和输出上限保持不变。SQLite 表 `expiry_attempts` 在创建新批次前锁定父批次，遇到超时只按上传文件和元数据找回回执。原批次目录的 `expiry/` 保存分批结果与证明，合并后再进入独立盲答。不要删除原始请求、证明或账本。
- 本机的用户级 LaunchAgent 调用 `resume_run.py`，绑定本轮计划摘要和提交记录，登录后检查主队列、修题、Edge 配音、打包和最终验收。日志为 `dist/luna-high/{resume,queue-expiry}.log` 与 `dist/ios-sync/{repair-expiry,finish-expiry}.log`。暂停或本轮完成时恢复程序退出。
- `finish_ios.py` 默认只检查进度。已为本次任务指定目标资源版本 v1.9.3-ios-resources 和前一版本 v1.9.2-ios-resources。所有分片和修题完成、无待处理录音或验收拦截后，逐题比对题文、答案、题位和音频。仅将校验通过的资源白名单上传至指定仓库的 GitHub 预发布版本，逐个复核下载后再切换本地 iOS 包。不提交 App Store 版本。远端分支或本地资源发生冲突时保留原版。

## 命令

```sh
# 只读状态及离线测试
.venv-luna/bin/python scripts/quiz/luna/batch.py status
.venv-luna/bin/python scripts/quiz/luna/test_luna.py

# 仅收取已提交的批次，不发新题
.venv-luna/bin/python scripts/quiz/luna/batch.py collect
```

新计划依次使用 plan.py、benchmark.py、batch.py pilot。plan.py 会更新当前计划，运行中的任务不得重编译。检查 benchmark.json 和四科样本后，queue_run.py --reviewed 需要该版 pilot 的 12 位哈希前缀。它会提交付费任务，先保留低并发。批次回包按 custom_id 匹配，不依赖顺序。同一创建请求不会因网络错误而自动重发。准备新实验时先归档前一版数据。

## 语音验证

旧的 scripts/tts/batch_tts.py 使用本地 Qwen3-TTS CustomVoice。指定 --model-dir 为本地快照目录并设置 HF_HUB_OFFLINE=1 和 TRANSFORMERS_OFFLINE=1 可以脱网生成。scripts/tts/edge_tts_batch.py 请求微软在线朗读服务，不需要 OpenAI Key。正式分发前单独核对语音服务与模型授权。旧 manifest.json 不代表当前全部课本。重新制作前应基于审核通过的 spoken 文本、语言、音色、语速和引擎版本重新计算指纹，复用相同音频，先验证每个题干路径再发布。

## 12 月 26 日复核版

本节覆盖上文的首轮预算与校验阈值。当前运行的生成和遮住答案重做两类 Batch 共用 SQLite 账本，按输入字节加缓冲及输出上限保守预留，累计上限 5.5 亿 tokens 和 95 美元。此前同步样本独立计费，留出 3 美元余量。该上限只约束本工作区的批量任务。任务不自动上传 App、不更改线上教材。

- references.py 按同册、版次、单元、标题匹配，保留命中的整篇课文和来源页码。单元挑战带同单元知识摘要。science-g6down 的实验另用 PDF 66–68 页的 OCR。ocr.swift 使用 macOS Vision，输入参数为 PDF、起页和止页。按页码读取确切书目，未核实的跨册引用不视为已证实。
- upgrade.py 在暂停时以现有 plan.json 为源，仅重编未提交分片到 plan-next.json，复查后才替换计划。已经提交的原文保持不变，复核请求补齐上下文。不得对正在运行的计划执行 plan.py。
- queue_run.py 同时管理生成和复核。review_queue.py 给 Luna High 隐去拟定答案与解析，独立解题。quality.py 逐题比对并隔离有争议的内容。每批复核缺课超过 10% 或通过题量低于 70% 时停止续交。以各批次 quality.json、screened.jsonl 与 quarantine.jsonl 为准，早期 audit.json 只表示原始结构校验。通过机器检查不等于教师审校通过。
- voice.py 对通过的题干口播生成 Edge 试听，按文本、语言音色与语速去重。单独线程串行处理语音批次，限速每秒一个请求，复用已有草稿，音频只写入 dist/luna-high/edge。voice-status.json 为 MP3 校验结果。未核实分发权限前不自动发布。暂停续交不会终止已发出的 API 请求或正在合成的语音。

## 全量并发提交更新

2026-12-26 17:43（多伦多），使用 submit_all.py 一次性并发提交了当时剩余的 27 个生成分片。此前的 3 分片并发限制已解除。初次提交清单见 dist/luna-high/submission-status.json，动态收取状态见 progress.json。queue_run.py 负责收取、复核和语音。低通过率分片写入 quality-hold.txt，暂停该分片语音，不中断其他已提交任务的收取。不要清空账本或重新创建已提交任务。

## 复核、配音与增量打包

本地任务在项目根目录运行，使用 Python 3.11 或以上版本、FFmpeg、pkg-config、Xcode 和 requirements.txt 中的依赖。保持登录会话和网络可用。所有生产文件存放在 dist 下，API 账本单独保留。

- retry_screened.py 默认只编制计划。带 --start 才会创建付费补题批次。只重做原计划中隔离、缺失的题位，使用同一模型、严格 JSON 和独立盲答。主任务复核结束前，补题生成预留限 6 美元。之后按账本剩余额度为盲答预留空间，补题与盲答共同受全局 95 美元和 5.5 亿 token 硬上限约束。结果在 dist/luna-high/repairs。待确认收据会阻止重复提交。
- companion.py 每 20 秒检查已复核内容。题干复用主任务的 Edge 录音，补齐选项与解析，失败项五分钟后重试。语音映射要求题位、声音配置、文本和已解码文件相符。voice-status.json 中 complete 才是题干、所有选项和解析都可用的题数。原队列的 voice_mapped 只统计题干。
- repair_content.py --apply 仅适用于 v1.9.0 纠错。先备份有更改的课时，再以文件替换方式写入纠错数据。旧录音按引用清理。cleanup.py 默认只报告，--apply 仅用于本次已验收的 release-1。
- materialize.py 以教材 ID、课时 ID、题位和题目 ID 核对后覆盖单个题位。缺项沿用已验证底本。保留专用数感互动，不改变学生历史 ID。used.json 和 held.json 分别记录已采用及暂缓项。
- sync_ios.py --base dist/ios-sync/resources --tag v1.9.1-ios-resources --watch 按照新配齐的 500 道题为一批生成本地增量包。队列清空时也会生成。通过 Swift 判分、完整引用、哈希和 ZIP 校验后，dist/ios-sync/updates/current.json 才指向新快照。未改动的包保留原发布标签。仅替换前一次临时快照，不覆盖 GitHub 已发布的文件。
- 包内只允许有课程数据、课本原页、故事图、语音和许可。后续正式发布需以新的不可变版本上传已通过验收的资源，验证公开下载后再更新 iOS 清单和版本地址。商店构建独立于资源发布。

执行 `.venv-luna/bin/python scripts/quiz/luna/coverage.py` 即可从当前工作区重新生成逐册验收表 `dist/ios-sync/coverage.csv`。表中“已发布新版题”“当前增量包新版题”是两个快照各自包含的题数，不能相加。每册音频按独立路径计数，跨册引用同一录音会重复计入分册汇总。

### 增量验收和旧文件处理

配音进程复用按音色、语速和口播文本寻址的音频，在补录时并行检查已有文件。网络请求共享限速与退避。发现坏录音会重新排队。题干、选项和解析全部通过解码，题位才进入 voice-ready.json。打包时再次核对题位、文本、音频路径和 MP3 内容指纹。

1. 先运行 `python -m unittest discover`，从本目录执行。其余命令从项目根目录执行。增量验收结果保存在 `dist/ios-sync/updates/current.json`。
2. `scripts/quiz/luna/release_ios.py TAG --pin N` 固定已验收的 N 道新版题，复核内置包和所有分册包。复用 v1.9.1 的未变化文件。新版本只上传 packs 内的清单、内容许可和差异包。不要上传模型原始响应、语音任务记录、回滚文件或任何凭证。
3. 上传并发布配套的不可变资源版本后，`release_ios.py TAG --verify-live` 按公开下载路径核对文件长度及 SHA-256。`--activate` 会先执行同样的校验，再将资源版本、内置包和清单一同切换。已发布的分册包需留给旧版客户端继续使用。
4. 更新本地生成数据前，以 `refresh_local.local_state()` 留存各 JSON 的摘要。仅在当前数据与摘要一致时，才使用 `refresh_local.py TAG 摘要文件 --apply` 安装通过验证的课时。先安装录音，再更新对应题目。不会修改 PDF、Markdown、历史答题记录或已提交的生成任务。
5. `retire_audio.py 归档名` 预览孤立的合成录音，带 `--apply` 移到 `dist/ios-sync/retired`。归档保留相对路径。保留课本、界面和补充材料引用，以及同名 MP3 与 Opus。缺少有效引用或课本数据不完整时中止。

验收表只按题位计数。Luna 的 rewrite 和 keep 分开统计，保留原题也会核对新版口播。未通过的题位继续使用已纠错的底本。发布、增量验收和配音齐全三列互相重叠。
