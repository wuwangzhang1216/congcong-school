# 聪聪学堂 iOS 版构建 17 的教材录音审计

这组脚本从 1.1（16）实际应用包和同版教材快照出发，核对 97 册教材，再生成 17 号构建的逐字段换音清单。脚本只读取教材、历史录音和发布凭据，结果写入 `dist/ios-audio17`。下列命令不请求在线合成、不安装应用，也不改写教材正文。

## 复核已保存的结果

在仓库根目录运行 `python3 -B scripts/tts/ios17/audit_coverage.py`。完整审计产物和生成计划都在时，脚本会核对每个字段的文案、旧地址、目标语种及口播键，断言计划与审计目标逐项一致。摘要在 `dist/ios-audio17/audit/coverage.json`。

| 最终分类 | 引用数 | 依据 |
| --- | ---: | --- |
| 保留的语音键可核录音 | 376,335 | 从口播稿、音色、语速反算键，用原始 MP3 的 SHA-256 找到对应 AAC，逐字节核对发布包 |
| 保留的旧录音 | 20,264 | 历史账本明确标识晓晓，教材文本与旧哈希一致，原始 MP3 与包内 AAC 解码波形相关系数至少 0.92876 |
| 计划换音 | 45,144 | 88 册、36,099 个原地址，按语种与口播稿去重后共 34,702 个有效任务 |
| 合计 | 441,743 | 97 册的有效字段 |

数字工坊单独核对 18 道题、90 处引用和 53 个去重文件。这些文件也用于一年级数学。84 个旧地址在不同语境下需要不同语种，因此必须按 `file` 和 `idx` 定位，并检查原始 `ref`。单改原文件或给 URL 加参数会影响其他教材，或继续读到沙盒中的旧文件。

语音键和载荷核对确认了生产记录与打包文件的对应关系。波形比对衡量同一段录音转码前后的一致性。两种检查都不能替代教师试听、语音识别或新包解码验收。换音清单只记录制作目标，最终录音还需执行打包后的 `verify.py` 验收。

## 在归档副本中从头重建

以下步骤会重写审计中间文件和计划文件。请使用独立的历史快照副本，保持 `dist/ios-audio17` 下无旧的 `.plan` 文件，避免把旧的增量叠到新一轮。需要 Python 3.14、原项目的 `.venv-luna` 和可导入的 PyAV、NumPy。解码器也会在 `dist/ios-audio17/py` 中查找依赖。不要启用 Python 的 `-O`，它会关闭审计断言。

历史输入包括 1.1（16）真机构建产物、同版 `Resources`、`dist/ios-sync/v1.9.5-ios-resources/packs`、`dist/issue78` 与 `dist/issue78-fix` 对应的发布包和配音记录。还需保留 `dist/luna-high` 原题和复核数据、`dist/ios-sync/edge` 原始录音、`dist/m4a-cache/24k` 及旧 Web 音频。旧音色依据是 `release/audio-version-map.json`、`release/pinyin-audio-manifest.json` 和 `deploy-output` 内的历史 Edge 安装账本。单独检出源码不包含这批本地产物。旧应用包位置有变时，将环境变量 `AUDIT_BASELINE_APP` 指向保存的 `ChinaTextbookStudy.app`。

```sh
set -eu
scripts_dir=scripts/tts/ios17
output_dir=dist/ios-audio17
python3 -B "$scripts_dir/prepare_input.py"
python3 -B "$scripts_dir/audit_inventory.py"
.venv-luna/bin/python -B "$scripts_dir/audit_language.py"
for phase in reuse legacy pcm targets proof extra entities wording symbols
do
    python3 -B "$scripts_dir/audit_$phase.py"
done
cp "$output_dir/audit/extra.jsonl" "$output_dir/extra.jsonl"
cp "$output_dir/audit/wording-fixes.jsonl" "$output_dir/fixes.jsonl"
cp "$output_dir/audit/entities.jsonl" "$output_dir/entities.jsonl"
python3 -B "$scripts_dir/plan.py" existing extra fixes entities
python3 -B "$scripts_dir/audit_coverage.py"
```

原批次在制作途中补过一次 `mixed.plan`。一次性重建采用完整的 `wording-fixes.jsonl`，已覆盖这些修订，无须再叠加增量。分批产生的旧任务数和一次性重建可能不同，最终应用的 45,144 处字段和 34,702 个目标应一致。

## 证据位置

- `pack.json` 和 `bytes.tsv` 保存初始包与修订文档核对结果及 AAC 摘要。种子包中 158 个原文件在修订后已无有效引用。
- `physical.json` 和 `physical.jsonl` 保存第一轮筛选后 377,357 处引用、328,069 个路径的实体核验。后续语义修正覆盖其中一部分。
- `legacy.jsonl`、`pcm.jsonl` 和 `workshop.json` 保存旧音色凭据、波形核验及数字工坊的字段依据。
- `ocr.json` 记录 5 处仅修正口播的识别杂词。三下、四上核对本地教材图，六下参照[《北京的春节》课文](https://hanchacha.com/yuwen/16978583483787.html)。
- `existing.jsonl` 保存在输出根目录，`extra.jsonl`、`wording-fixes.jsonl`、`entities.jsonl` 保存在 `audit` 子目录。后者在相同字段上优先。只保留目标语种及口播稿完全匹配的可复用录音。
