# 聪聪学堂 iOS 海报制作记录

本组横幅和三张海报的背景使用 Codex 内置 imagegen 绘制。前三个提示词使用 App 内的[聪聪挥手](../../../apps/mobile/ChinaTextbookStudy/Resources/Assets.xcassets/PandaWave.imageset/PandaWave.png)作为造型参考。iPad 的天空背景单独生成。界面来自[模拟器截图](README.md)，没有交给模型重绘。

## 更新海报

1. 把新截图按[排版文件](posters.html)里的文件名放入 `screens/`，保留整个屏幕和原始比例。iPad 横屏截图导出时按 EXIF 方向显示，宽边在上。配图在 `art/` 下。
2. 在浏览器打开同目录的 `posters.html`。分别截取 `#math`、`#reading`、`#ipad` 三个元素。当前导出使用 1586 像素宽的视口和 1.5 倍像素密度。设备边框、圆角和阴影都由页面样式生成。
3. 以 WebP 保存为同名文件，确认题目、选项、操作按钮完整，检查[首页](../../../README.md)和[截图页](README.md)中的图注。横幅直接由生成图转存为 `banner.webp`。

## 绘图提示词

### [首页横幅](banner.webp)

```text
Use case: ads-marketing. Create a finished, ultra-wide 3:1 horizontal panoramic website header for a free Chinese elementary education app for iPhone and iPad. Image 1 is the reference for our own little panda character Congcong. Keep the exact character identity and the clean tactile 3D toy style, white face, shiny navy eye patches, friendly expressive eyes, peach blush, sprouting two lime bamboo leaves, lime scarf with gold clasp, navy paws, turquoise school bag, golden book.
Art direction: a polished art-directed premium 3D children's picture-book world on a luminous pale sky blue to powder cyan sky with a few round fluffy clouds, vivid rolling spring hills along the bottom perimeter, tiny daisies and leaves. A big, joyful, beautiful single panda leaps towards us on the RIGHT, from a magical open book with a tiny pop-up elementary school campus and a curving path like a miniature diorama, a single paper airplane and a couple small floating gold stars in the sky. Show the full panda and the book. Silky soft matte vinyl and paper, bright sunlight from upper left, tactile and luminous soft shadows, clean, confident cheerful shapes. Exceptional clarity at thumbnail size. The panda is the star, not the scenery.
LEFT half reserved for beautifully crafted, very large, bold, perfectly legible, simplified Chinese typographic wordmark in deep ink navy, playful rounded forms like an original children's book masthead, subtle white beveled outline and a tiny sprout accent. All four characters in a single line, occupying almost half the banner's width. The exact title is "聪聪学堂". Under it add ONE much smaller, crisp clean dark navy medium-weight line, exactly "把小学课本装进 iPhone 和 iPad". Perfect Chinese orthography and exact Apple letter case. Center these two lines together within the left half. No other text or symbols anywhere, no logo, no badges, NO screens, no electronic devices. Ample breathing space at all edges. Full-bleed panoramic landscape image, width three times the height, no border, no panels.
```

### [数学海报背景](art/math.webp)

```text
Use case: illustration-story. Make the clean LANDSCAPE 16:10 full-bleed illustrated backdrop for a premium iPhone learning poster. Image 1 is our own panda mascot reference. Use the very same recognisable 3D model, bright eyes, sprout, scarf, blush and materials.
STRICT asymmetrical composition: the leftmost 36% is a charming little 3D diorama. Center the panda at x=18%, y=66%. Our smiling panda sits on the floor with a few smooth chunky toy building blocks, stacking a miniature cheerful yellow schoolhouse with a red roof, round clock and blue windows. A couple of apple-red counting beads and a yellow star nearby. Close grouping of chunky shapes. Make the panda large within that left third. Soft cream light, a little cast shadow on the warm, matte apricot floor.
The entire right 62% MUST BE EMPTY soft butter-yellow studio background all the way across. The top left quarter should also be plain soft pastel vanilla. We'll place all text and phone mockups separately later. Seamless gradient from pale vanilla at top to peachy golden at bottom, no seam, no dividing line. Subtle ambient occlusion, tactility of refined, soft matte collectible toys, soft reflections, premium product photography, joyful and elegant. No lettering, no numbers, no text whatsoever, NO phone, no other devices, no frames, no props on right, no watermark. Single continuous background.
```

### [听读海报背景](art/reading.webp)

```text
Use case: illustration-story. Create a horizontal landscape 16:10 full-bleed illustrated backdrop for a premium iPhone literacy poster. Image 1 is our own original mascot identity reference. Use the exact same adorable miniature panda, head sprout, green scarf, golden clasp, blush and deep navy limbs, soft toy-like 3D finish.
STRICT asymmetrical layout: keep everything of interest within the RIGHTMOST 36 percent. At x=82%, y=66%, a smiling panda is sitting reading an open yellow storybook by a very small aqua pond, with one little white goose with orange beak looking toward the book, one lotus lily pad and a couple small leaves. A compact, iconic and delightful diorama, tactile toy-like shapes. Make the panda large within that right third. Hints of gentle water ripples directly under them.
The whole LEFT 62 percent MUST BE EMPTY, smooth light pastel mint-aqua background all the way across. The top right quarter should also be clean empty mint. We'll place all typography and screens later. Continuous soft gradient from pale mint above to pool turquoise below with seamless floor, no borders, no dividing line. Sunlit, beautiful soft shadows and subtle ambient occlusion, joyful high-end designer toys. No writing, no letters, no type, NO screens, no devices, do not draw a frame, no watermark, no extra objects.
```

### [iPad 海报背景](art/ipad.webp)

```text
Use case: ads-marketing. Create one full-bleed, landscape 16:10 scenic backdrop for a premium iPad product showcase. Like a delightful miniature toy world, tactility of smooth soft matte vinyl with realistic soft shadows from upper left. The central 80% of the composition will be fully covered by a large landscape iPad added later, so leave it completely empty, continuous pale blue sky. ALL decorative elements must be concentrated on the extreme outside edges.
Art direction: clear luminous sky gradient from vibrant sky blue along top to pale powder blue at the horizon, a tiny white folded paper airplane banking up at the far left edge with a white dashed looping trail, pillowy soft white clouds peeking in from both side edges at slightly different heights. A sliver of vibrant spring green rolling hills in the bottom 9%, with a few round toy daisies and plump playful leafy plants peeking into each of the lower two corners. Soft sunny high-key lighting, detailed 3D studio diorama render, clean and elegant children's picture book styling, seamless edge to edge. A serene, light, sunny day. No characters, no buildings, no animals, no writing or text or symbols, no borders or shapes in center, absolutely NO electronic device, NO tablet or screen, no frame, no branding.
```
