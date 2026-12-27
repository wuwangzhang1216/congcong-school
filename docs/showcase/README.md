# 聪聪学堂 · 产品视觉

当前首页使用 [iPhone 和 iPad 模拟器截图](ios/README.md)与[新版横幅和海报](ios/artwork.md)。

## 旧版 Web 海报存档

下列海报保留 2026 年 10 月的 Web 展示效果。功能海报以产品截图为参考，通过内置 imagegen 生成手机、平板与笔记本展示场景。

| 素材 | 尺寸 | 内容 |
| --- | --- | --- |
| [品牌横幅](../banner.svg) | 1600×500 · SVG | 聪聪学堂与熊猫聪聪 |
| [品牌主视觉](../visuals/hero.png) | 1586×992 · PNG | 学习，从好奇心开始 |
| [互动练习](../visuals/feature-learning.png) | 1586×992 · PNG | 双 iPhone：点数、反馈、保存进度 |
| [课文听读](../visuals/feature-reading.png) | 1586×992 · PNG | 平板与手机：原页对照、听全文、跟读 |
| [故事与衣橱](../visuals/feature-explore.png) | 1586×992 · PNG | 笔记本与平板：故事阅读、阅读理解、装扮 |

### 查看旧版画廊

[静态画廊](../web-showcase.html) 可在本地打开并放大图片；也可在仓库根目录运行：

```sh
python3 scripts/media/preview_showcase.py
```

访问 `http://127.0.0.1:3037/web-showcase.html`。支持键盘打开图片、Esc关闭并返回原焦点。

### 旧版素材来源

2026-10-16 使用 Codex 内置 imagegen 生成，输出原生 1586×992 PNG，没有放大或裁切。主视觉提示词见[品牌生成记录](imagegen-prompts.md)，三张设备海报的提示词与截图映射见[功能生成记录](feature-prompts.md)。

功能海报是设备展示效果图，屏幕内容有生成重绘，不是原始截图，也不构成真机运行、验收或原生App支持的证据。真实UI以 [原始截图](../screenshots/web/) 和实际产品为准。截图采集于2026-10-15的 `codex/ux-quality-repairs` 本地生产构建，手机画面为浏览器视口模拟；iOS历史截图另行标记。UX修复状态见 [PR #13](https://github.com/wuwangzhang1216/ChinaTextbookStudyFree/pull/13)。

旧版横幅 `docs/banner.svg` 使用当时的熊猫图标。旧版素材的像素尺寸、长度与 SHA-256 见[素材清单](capture-manifest.json)。
