# 三年级上册新增教材

[Issue #78](https://github.com/wuwangzhang1216/congcong-school/issues/78) 的两套教材在六三制书架并列展示。原有人教版数学、PEP 英语和五四制教材的 ID 与进度保持原样。基于 v1.9.5 的 95 册资源，新增两册后共 97 册。

| 分册 | 普通课 | 挑战 | 课堂题（含挑战） | 原创故事 | 阅读题 |
|---|---:|---:|---:|---:|---:|
| 北师大版数学 | 41 | 11 | 312 | 48 | 384 |
| 沪教版英语 | 24 | 8 | 192 | 32 | 256 |

目录、课时、练习底稿及知识提纲参考 [jasonz77 的贡献](https://github.com/jasonz77/congcong-school/tree/4fe4d0a8de69b295230b72fcf707dc0a14cb8db8)。数学按[北师大版目录](https://www.jiaocaixiazai.com/book/66e175c4-e1a7-4d09-b9d3-36865b91ff39.html)安排 8 个单元、2 个综合实践和 1 个数学好玩板块。英语采用[上海教育出版社三年级起点目录](https://www.haoduoyun.cc/book/hjb/yingyu/ub3s/16.shtml)，从 How do we feel? 到生日主题，共 8 个单元。书号中的年份沿用项目标识，未逐页核对特定印次。iOS 选书页使用版别、学科和年级标识。

课堂练习、解析、提示、故事和理解题由 AI 辅助编写，每课 6 题，每个单元或活动至少 4 篇故事，每篇 8 题。数学另为「里程表」「欣赏与设计」「货比三家」「生活中的小数」补充 4 篇故事，确保两册的每节普通课都有关联阅读。每道阅读题标有原文依据。英语另有 8 组词汇与原创对话，共 84 条跟读。两册均未收录教材扫描件或整篇教材原文。

## 内容与校验

- 书号分别为 `g3up-beishida-2026` 和 `english-g3up-hujiao-2026`。目录和题库在 `output`，读物在 `content/readers/<书号>`。共享的并列版本清单在 `content/editions/parallel.json`。
- 使用 Edge 的晓晓和 Ana 配音，语速为 -5%。题干口播、选项、解析、知识提纲、正文逐句和英语跟读各自对应音频。修正后的 AAC 录音随 iOS 资源包提供。Web 沿用源文件与 MP3 分离的构建方式，iOS 包使用 AAC。
- 构建后运行 `node_modules/.bin/tsx scripts/checks/grade-three-editions.ts apps/web/public --audio`，检查两册目录、课时、判分、阅读依据与音频。未安装音频时可去掉最后一个参数检查文本。Swift 判分与资源包校验也已在本地执行。
- 自动检查验证格式、选项、判分与资源对应关系。尚未完成教师逐题审校或逐段人工试听。

## iOS 离线资源

应用内以 97 册书架和清单为准。原 95 册的下载链接和凭证继续使用历史版本。两册新增教材由安装包中的 `grade-three.zip` 安装，另有 `edition-corrections.zip` 和 `edition-voices.zip` 共同提供历史版本勘误。按原 JSON 的 SHA-256 精确匹配修订文件，其他版本保持原样。两册新书和两册一年级起始教材均受保护，不显示移除操作。

在保留本地候选、勘误来源、配音及历史分包的制作机上，运行以下命令可重新打包。原始工作目录为 `dist/issue78`，修正内容和音频位于 `dist/issue78-fix/content` 与 `dist/issue78-fix/voice`。从源码构建时，在仓库根目录执行 `python3 scripts/restore-ios-resources.py` 获取内置资源，无需重新生产题目或配音。

```sh
node scripts/grade_three_covers.cjs
python3 scripts/ios_grade_three.py --activate
```

合并清单与分包校验记录写入 `dist/issue78-fix/pack/packs/verification.json`。`scripts/checks/ios-distribution.py` 检查成品包的书架、离线指纹、文件摘要、插图数量及勘误分包。变更网络版本时需连同本地并列版本一起重新生成清单，避免覆盖新增书目。[v1.9.6 iOS 资源](https://github.com/wuwangzhang1216/congcong-school/releases/tag/v1.9.6-ios-resources) 已提供这两册的分包与内置资源。
