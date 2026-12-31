# 聪聪原生美术资源

本版用内置 ImageGen 生成透明背景的立体风格插画，未调用外部 CLI。App 用 48 张透明 PNG 表现 12 套造型，配合 SwiftUI 分层绘制眼睑、手臂和粒子。每套造型有独立的眼睛位置、脸颊轮廓和肩膀转轴。

## 聪聪的八种心情

桌面图标默认随学习状态变化。打开应用、从后台返回或完成学习回到主界面时，应用会按当天的学习记录选择表情。更新会避开课堂、结算和待处理的奖励。图案没有变化时不会重复请求。换图标后，iOS 会显示系统提示。应用关闭期间，小组件可以按时间表更新，桌面图标等到下次进入应用再同步。

在「个人主页 → 设置 → 桌面图标」可以固定一个表情，也可以恢复「自动跟随学习状态」。选择保存在本机。升级时，原来使用备用图标的设备会保留固定选择。旧版没有区分手动选回「开心」和从未选过，两种情况都会启用自动模式。

开心是主图标，另外七个图标由 [project.yml](project.yml) 声明。运行 `bash scripts/media/build-ios-icon.sh` 可从仓库根目录检查全部八张原图。

[小组件](ChinaTextbookStudyWidget/StreakWidget.swift) 和 App 共用 [表情预览图](Shared/MoodArt.xcassets) 与 [心情规则](Shared/PandaMood.swift)。点学习路线上的聪聪可以看到当天的问候。地图和结算页的全身动画沿用已穿戴的装扮。

| 学习记录 | 心情 |
| --- | --- |
| 初次见面或昨天学过，今天还没学 | 开心 |
| 今天学过 | 兴奋 |
| 今天学过且连胜至少 7 天 | 得意 |
| 完整缺席 1 天、2 天、3～4 天、5～6 天、7 天及以上 | 依次为疲惫、委屈、生气、沮丧、睡着 |
| 完整缺席至少 3 天后重新学习 | 优先显示兴奋和欢迎语，当日有效 |

按设备本地日历计算完整缺席天数。完成课程、首次完成阅读或参加复习都会更新记录，复习得零分也算。补签仅修复连胜。

## 桌面和锁屏小组件

构建 16 在「个人主页 → 设置 → 小组件」中提供四种主屏幕预览。[共享组件视图](Shared/PandaWidgetFace.swift)根据本机进度绘制预览。添加时长按主屏幕空白处，轻点「编辑 → 添加小组件」，搜索并打开「聪聪学堂」。系统选择器的前三页为「聪聪的心情」，向左轻扫到第 4 页即可选择「聪聪大头照」。轻点「添加小组件」，拖到合适的位置后轻点「完成」。

| 名称 | 支持位置 | 显示内容 |
| --- | --- | --- |
| 聪聪大头照 | 主屏幕小号 | 左上角显示火焰和当前连胜天数，今天学过后右上角出现绿色对勾。背景随学习状态变色，轻点继续学习。 |
| 聪聪的心情 | 主屏幕小号、中号、大号 | 表情、问候与连胜天数。中号和大号还显示今日经验和目标。 |
| 聪聪的心情 | 锁定屏幕圆形、矩形、行内 | 圆形显示连胜，矩形显示连胜和问候，行内按学习状态显示进度或问候。 |

小组件读取 App Group 中的学习快照，提前安排未来八个午夜的状态。已有学习记录、当天尚未学习且连胜仍可延续时，小组件还会在当地时间 18 点、21 点、23 点逐步变化。以昨天学过的用户为例，白天是开心，晚间依次为疲惫、委屈和生气。学完后改为当天的成就表情。首次使用或长期未学习时保留对应的基础问候。

快照变化时，应用请求 WidgetKit 刷新时间线。系统可能合并或延后刷新。即使应用未打开，小组件仍可按已提供的时间线变化。桌面 App 图标不使用这条时间线，固定图标也不会固定小组件的表情。

### 外观与交互检查

- 先在设置里检查浅色和深色预览，再在系统主屏幕和锁定屏幕实际添加小组件。分别检查大头照边缘、较长的连胜天数、问候换行、经验进度条和锁屏可读性。
- 在未完成学习的测试存档上记录晚间和跨日变化。完成学习后观察表情、连胜与经验是否刷新。记录系统实际显示时间，区分应用内预览和桌面实拍。
- 点按小组件通过 `cstf://streak` 继续学习。核对当前课程、未完成课程的续学入口和正在答题时的保护行为。

## 资源位置

- [原版挥手](ChinaTextbookStudy/Resources/Assets.xcassets/PandaWave.imageset/PandaWave.png)、[思考](ChinaTextbookStudy/Resources/Assets.xcassets/PandaThink.imageset/PandaThink.png)、[庆祝](ChinaTextbookStudy/Resources/Assets.xcassets/PandaCheer.imageset/PandaCheer.png)、[答错](ChinaTextbookStudy/Resources/Assets.xcassets/PandaOops.imageset/PandaOops.png)
- [应用图标](ChinaTextbookStudy/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png) 使用不透明的 1024 × 1024 PNG。运行 `bash scripts/media/build-ios-icon.sh` 可在仓库根目录检查格式。
- 所有装扮在 [Assets.xcassets](ChinaTextbookStudy/Resources/Assets.xcassets) 下。名称为 `Panda{装扮}{姿势}.imageset/Panda{装扮}{姿势}.png`，姿势依次为 `Wave`、`Think`、`Cheer`、`Oops`。装扮由存档 ID 去掉 `skin_` 后首字母大写得到，原版留空。资源目录由 Xcode 自动编译。

| 装扮 | 挥手 | 思考 | 庆祝 | 答错 |
| --- | --- | --- | --- | --- |
| 学士帽 | [GraduateWave](ChinaTextbookStudy/Resources/Assets.xcassets/PandaGraduateWave.imageset/PandaGraduateWave.png) | [GraduateThink](ChinaTextbookStudy/Resources/Assets.xcassets/PandaGraduateThink.imageset/PandaGraduateThink.png) | [GraduateCheer](ChinaTextbookStudy/Resources/Assets.xcassets/PandaGraduateCheer.imageset/PandaGraduateCheer.png) | [GraduateOops](ChinaTextbookStudy/Resources/Assets.xcassets/PandaGraduateOops.imageset/PandaGraduateOops.png) |
| 圆框眼镜 | [GlassesWave](ChinaTextbookStudy/Resources/Assets.xcassets/PandaGlassesWave.imageset/PandaGlassesWave.png) | [GlassesThink](ChinaTextbookStudy/Resources/Assets.xcassets/PandaGlassesThink.imageset/PandaGlassesThink.png) | [GlassesCheer](ChinaTextbookStudy/Resources/Assets.xcassets/PandaGlassesCheer.imageset/PandaGlassesCheer.png) | [GlassesOops](ChinaTextbookStudy/Resources/Assets.xcassets/PandaGlassesOops.imageset/PandaGlassesOops.png) |
| 派对锥帽 | [PartyWave](ChinaTextbookStudy/Resources/Assets.xcassets/PandaPartyWave.imageset/PandaPartyWave.png) | [PartyThink](ChinaTextbookStudy/Resources/Assets.xcassets/PandaPartyThink.imageset/PandaPartyThink.png) | [PartyCheer](ChinaTextbookStudy/Resources/Assets.xcassets/PandaPartyCheer.imageset/PandaPartyCheer.png) | [PartyOops](ChinaTextbookStudy/Resources/Assets.xcassets/PandaPartyOops.imageset/PandaPartyOops.png) |
| 金色皇冠 | [CrownWave](ChinaTextbookStudy/Resources/Assets.xcassets/PandaCrownWave.imageset/PandaCrownWave.png) | [CrownThink](ChinaTextbookStudy/Resources/Assets.xcassets/PandaCrownThink.imageset/PandaCrownThink.png) | [CrownCheer](ChinaTextbookStudy/Resources/Assets.xcassets/PandaCrownCheer.imageset/PandaCrownCheer.png) | [CrownOops](ChinaTextbookStudy/Resources/Assets.xcassets/PandaCrownOops.imageset/PandaCrownOops.png) |
| 法师尖帽 | [WizardWave](ChinaTextbookStudy/Resources/Assets.xcassets/PandaWizardWave.imageset/PandaWizardWave.png) | [WizardThink](ChinaTextbookStudy/Resources/Assets.xcassets/PandaWizardThink.imageset/PandaWizardThink.png) | [WizardCheer](ChinaTextbookStudy/Resources/Assets.xcassets/PandaWizardCheer.imageset/PandaWizardCheer.png) | [WizardOops](ChinaTextbookStudy/Resources/Assets.xcassets/PandaWizardOops.imageset/PandaWizardOops.png) |
| 宇航员头盔 | [AstronautWave](ChinaTextbookStudy/Resources/Assets.xcassets/PandaAstronautWave.imageset/PandaAstronautWave.png) | [AstronautThink](ChinaTextbookStudy/Resources/Assets.xcassets/PandaAstronautThink.imageset/PandaAstronautThink.png) | [AstronautCheer](ChinaTextbookStudy/Resources/Assets.xcassets/PandaAstronautCheer.imageset/PandaAstronautCheer.png) | [AstronautOops](ChinaTextbookStudy/Resources/Assets.xcassets/PandaAstronautOops.imageset/PandaAstronautOops.png) |
| 酷炫墨镜 | [SunglassesWave](ChinaTextbookStudy/Resources/Assets.xcassets/PandaSunglassesWave.imageset/PandaSunglassesWave.png) | [SunglassesThink](ChinaTextbookStudy/Resources/Assets.xcassets/PandaSunglassesThink.imageset/PandaSunglassesThink.png) | [SunglassesCheer](ChinaTextbookStudy/Resources/Assets.xcassets/PandaSunglassesCheer.imageset/PandaSunglassesCheer.png) | [SunglassesOops](ChinaTextbookStudy/Resources/Assets.xcassets/PandaSunglassesOops.imageset/PandaSunglassesOops.png) |
| 海盗船长 | [PirateWave](ChinaTextbookStudy/Resources/Assets.xcassets/PandaPirateWave.imageset/PandaPirateWave.png) | [PirateThink](ChinaTextbookStudy/Resources/Assets.xcassets/PandaPirateThink.imageset/PandaPirateThink.png) | [PirateCheer](ChinaTextbookStudy/Resources/Assets.xcassets/PandaPirateCheer.imageset/PandaPirateCheer.png) | [PirateOops](ChinaTextbookStudy/Resources/Assets.xcassets/PandaPirateOops.imageset/PandaPirateOops.png) |
| DJ 耳机 | [HeadphonesWave](ChinaTextbookStudy/Resources/Assets.xcassets/PandaHeadphonesWave.imageset/PandaHeadphonesWave.png) | [HeadphonesThink](ChinaTextbookStudy/Resources/Assets.xcassets/PandaHeadphonesThink.imageset/PandaHeadphonesThink.png) | [HeadphonesCheer](ChinaTextbookStudy/Resources/Assets.xcassets/PandaHeadphonesCheer.imageset/PandaHeadphonesCheer.png) | [HeadphonesOops](ChinaTextbookStudy/Resources/Assets.xcassets/PandaHeadphonesOops.imageset/PandaHeadphonesOops.png) |
| 桂冠加身 | [LaurelWave](ChinaTextbookStudy/Resources/Assets.xcassets/PandaLaurelWave.imageset/PandaLaurelWave.png) | [LaurelThink](ChinaTextbookStudy/Resources/Assets.xcassets/PandaLaurelThink.imageset/PandaLaurelThink.png) | [LaurelCheer](ChinaTextbookStudy/Resources/Assets.xcassets/PandaLaurelCheer.imageset/PandaLaurelCheer.png) | [LaurelOops](ChinaTextbookStudy/Resources/Assets.xcassets/PandaLaurelOops.imageset/PandaLaurelOops.png) |
| 绅士领结 | [BowtieWave](ChinaTextbookStudy/Resources/Assets.xcassets/PandaBowtieWave.imageset/PandaBowtieWave.png) | [BowtieThink](ChinaTextbookStudy/Resources/Assets.xcassets/PandaBowtieThink.imageset/PandaBowtieThink.png) | [BowtieCheer](ChinaTextbookStudy/Resources/Assets.xcassets/PandaBowtieCheer.imageset/PandaBowtieCheer.png) | [BowtieOops](ChinaTextbookStudy/Resources/Assets.xcassets/PandaBowtieOops.imageset/PandaBowtieOops.png) |

## 原生动作

- 学习地图和个人页的聪聪会主动挥手，点按可以再次打招呼。眼睑随机在 2.6 到 5.3 秒后眨动。眼罩遮挡的一侧保持不变，墨镜款用镜片反光回应。
- 正确时小跳、亮出奖牌并散开金星。错误时停下来翻看课本，伴随轻轻摇头和一滴汗。通关庆祝时连续跳两次并撒出彩纸。
- 在商店点击尚未拥有的装扮，可反复预览挥手、思考、答对和答错。预览不改变宝石或穿戴状态。
- 开启「减弱动态效果」时保留判题对应的静态表情。切题、换装、进入后台或视图关闭时取消当前动作。

## 原版生成提示词

```text
Create a single original brand mascot cutout for a premium Chinese textbook learning app. Fully transparent background. Portrait of a WHOLE tiny chubby baby panda, joyous, in an active skipping jump, waving with one raised paw, other paw hugs a small closed golden yellow school book with a white page edge. One little foot pointing out toward us, paw pads. Oversized broad round white head, small dark navy round ears, large sloped navy eye patches and glinting friendly eyes with white sclera, tiny oval button nose, little wide smiling mouth with red tongue, peach pink cheeks, TWO small vivid lime bamboo leaves sprouting as a tuft on top of its head. Bright spring grass-green neckerchief with small gold clasp, a little turquoise backpack behind, squat plump body, ink navy little legs and arms. Bold recognizable silhouette designed to also look adorable at 100 pixels. Astonishingly refined studio 3D character model, smooth tactile matte soft vinyl toy with broad specular highlights, gentle reflected colors, immaculate bevels, rich ambient occlusion at joins. Exquisitely soft high-key top left light. Saturated bright greens, vivid mango yellow, snow white, clean cool deep ink blue black. A hint of dynamic 3/4 pose facing left toward viewer. No outlines. Square composition: just ONE character dead center, fills 90 percent of square canvas, all paws, leaves, ears fully visible, small clear margin surrounding. Absolutely isolated with transparent background, nothing else, no ground or shadow under feet, no other elements, no text, no lettering, no signs, no watermark.
```

原版挥手图作为后续编辑输入。共用以下开头，每次追加一个动作或图标要求。

```text
Use this exact original panda mascot's 3D model and identity. Match its very high quality finish, eye markings, dark navy fur, cheek blush, little leaf sprout, green neckerchief and warm golden clasp precisely.

[Think]
Change only the pose and expression. The same panda sits with his golden schoolbook OPEN across his lap, one paw beneath his chin, gaze slightly upwards and toward the right, one eyebrow subtly raised, curious expectant warm expression, thinking about an interesting problem. Both feet facing us and legs relaxed. Transparent background. No other objects.

[Cheer]
Change only pose and expression. The same panda is celebrating success. He is jumping for joy with BOTH arms raised above his head, each paw open. Both eyes closed into two inverted U shapes with happy smile, joyful open mouth. Replace book and backpack with a large golden star-shaped medal on a blue ribbon hanging around his neck. Transparent background. No other objects.

[Icon]
Transform this original mascot into a polished iOS App Store icon image. Full-bleed perfectly SQUARE opaque 1:1 image, edge to edge bright sky blue background with a subtle light cyan top left to deeper azure blue bottom right gradient. No margins, no rounded corners, no border, no text or letters. Super close up centered portrait of the same happy panda with both eyes and ears visible. Adorable happy face fills 85% of canvas, slight playful tilt, both green leaves fit completely at top with a little space overhead, golden book and scarf peeking from the bottom, body cropped by the bottom edge. No hand waving. Bold clean silhouette giving superb legibility at tiny icon sizes.
```

## 装扮生成提示词

每套装扮按挥手、思考、庆祝顺序传入三张原版图，开启透明背景。每次用一段配件描述替换 `%OUTFIT%`。生成后沿透明间隔拆成三张独立 PNG，保留原始比例和透明通道。海盗船长使用文末的修订稿以固定眼罩方向。

```text
Create a clean 3D outfit pose sprite strip for a Chinese textbook learning app, referencing these three render files of our original mascot Congcong. Landscape extra-wide aspect ratio around 3:1. TRANSPARENT background with real alpha. Show exactly THREE full-body cutouts SIDE BY SIDE, one single horizontal row, three completely separate, evenly spaced figures centered in three equal thirds. Nothing cropped. Large clear gaps between silhouettes, no touching, generous transparent margin around all edges. No text, labels, panels, shadows on ground, scenery or extras.
Edit ONLY by adding the EXACT SAME WEARABLE to each of these three poses. %OUTFIT%
Keep the same panda's identity from all references exactly, plush plump proportions, large white rounded head, dark navy panda markings, pink cheeks, little paw pads, expressive eyes, lovely joyous mouth. Preserve pristine smooth matte soft vinyl 3D quality, clean soft studio light from upper left, gentle contact shadows from the new accessory to the head or body, detail, saturation and proportions. The new wearable must fit physically, follow each head tilt and be large and recognizable at icon size.
LEFT third copy first reference: skipping waving panda, one paw in the air, yellow closed schoolbook held to chest, teal backpack, one foot forward. MIDDLE third copy second reference: seated thinking, eyes looking up, one paw on chin, OPEN yellow book on lap, both feet out. RIGHT third copy third reference: jumping celebrating eyes closed into happy curves, both paws raised high, star medal on blue ribbon, no book. ONE outfit, three distinct poses, same scale. No missing limbs, keep feet, hats and paws complete, transparent space between.

[Graduate]
A substantial black-indigo graduation mortarboard cap, flat square tilted top, rich gold piping, a thick golden tassel dangling at the right side near the ear, small golden button. Let a few green sprout tips peek from behind.

[Glasses]
A pair of oversized ROUND warm amber tortoiseshell spectacles with chunky orange-brown rounded rims, shiny gold nose bridge, golden hinges, subtle glass highlights. CLEAR transparent lenses, absolutely preserve and show the eyes underneath. Keep the green sprout.

[Party]
A bright festive cone party hat with broad diagonal rainbow spiral stripes in turquoise, sunshine yellow, coral, lavender and a big fuzzy coral pompom at the tip. Keep a hint of sprout beside the hat.

[Crown]
A deluxe shiny golden little king's crown with plump rounded points, gold pearl tips, one big ruby-red central gemstone and two turquoise gems. Sturdy, chunky, charming royal regalia. Some green sprout peeking out.

[Wizard]
A striking, rich violet-purple wizard hat with soft folded bent tip, gently curled wide brim, gold crescent moon and big golden stars, and a turquoise band with a small gold buckle. Cute and readable silhouette.

[Astronaut]
A highly legible astronaut space helmet. Crystal clear spherical bubble visor encases whole head including ears with subtle glossy cyan rim glints. Chunky white and space-blue ear modules with orange circles, a white collar with cobalt trim. Face and sprout very clear behind glass. Leave book, scarf and arms visible in front of the helmet or below.

[Sunglasses]
Chunky very cool glossy midnight-blue wayfarer sunglasses, rich cobalt blue-black mirrored opaque lenses with diagonal highlights. Black rims and small lightning yellow details on the temples. Preserve sprout, cheeks and smile.

[Headphones]
An unmistakable chunky luxury DJ headset in electric sky blue and deep royal blue, an arched padded headband going over head, large glossy circular earcups hugging the sides with tangerine-orange centers and glowing aqua concentric rings. Bright green sprout peeks through the arch.

[Laurel]
An elegant victorious champion's classical Olympic golden laurel wreath circling the forehead. Two sweeping branches of large sculpted metallic gold laurel leaves rising from each temple and curving inward toward the sprout, two small emeralds. Open at top center, sprout visible.

[Bowtie]
A very prominent and generously wide scarlet red satin bow tie with two rounded loops and a red knot at its neck IN PLACE OF the lime green scarf. Add tailored dark navy tuxedo lapels with a crisp white shirt collar. Keep the original green leaf sprout, book and visible gold star medal in joyful pose.

[Pirate]
Create a clean 3D outfit pose sprite strip for a Chinese textbook learning app, referencing these three render files of our original mascot Congcong. Landscape extra-wide aspect ratio around 3:1. TRANSPARENT background with real alpha. Show exactly THREE full-body cutouts SIDE BY SIDE, one single horizontal row, three completely separate, evenly spaced figures centered in three equal thirds. Nothing cropped. Large clear gaps between silhouettes, no touching, generous transparent margin around all edges. No text, labels, panels, shadows on ground, scenery or extras.
Edit ONLY by adding the EXACT SAME WEARABLE to each of these three poses. A playful sea captain pirate outfit. Dark navy rolled tricorne hat with bright gold trim, a gold anchor emblem centered on the front and a red bandana knotted at the side. A small black pirate eyepatch over just one eye, thin black strap. Other eye visible. No weapons, no skull. The eye patch is ALWAYS over the eye on the RIGHT side of the image in ALL three poses. This is critical, especially in the center thoughtful seated pose where the viewer's RIGHT eye must be covered in black while viewer's LEFT eye is visible looking upward. Red bandana knot on image right in all three.
Keep the same panda's identity from all references exactly, plush plump proportions, large white rounded head, dark navy panda markings, pink cheeks, little paw pads, expressive eyes, lovely joyous mouth. Preserve pristine smooth matte soft vinyl 3D quality, clean soft studio light from upper left, gentle contact shadows from the new accessory to the head or body, detail, saturation and proportions. The new wearable must fit physically, follow each head tilt and be large and recognizable at icon size.
LEFT third copy first reference: skipping waving panda, one paw in the air, yellow closed schoolbook held to chest, teal backpack, one foot forward. MIDDLE third copy second reference: seated thinking, one visible eye looking up while eye on right is covered, one paw on chin, OPEN yellow book on lap, both feet out. RIGHT third copy third reference: jumping celebrating eyes closed into happy curves, both paws raised high, star medal on blue ribbon, no book. ONE outfit, three distinct poses, same scale. No missing limbs, keep feet, hats and paws complete, transparent space between.
```

## 答错姿势生成提示词

使用每套装扮自己的挥手图作为编辑输入，开启透明背景。按以下模板逐个替换 `%SKIN%`。文件以 720 × 720 PNG 放入对应的 Oops 资源目录。

```text
Edit our original 3D character from this learning app to create the "oops, let me think again" pose illustration. Square, isolated on real transparent alpha background, one whole panda, no other elements. Keep the reference character with the SAME outfit and accessories exactly. %SKIN% Strictly preserve its chubby proportions, oversize round white head, deep navy velvety soft ears, dark tilted eye patches, peach cheek blush, tiny pink paw pads, neckwear, tuft and teal backpack, precise warm studio light, premium smooth matte 3D designer toy surface, high quality sculpted bevels.
Change the action: sitting down with little feet facing us, golden schoolbook open on its lap. Head tilted a little down toward the book. One paw holding the open golden book, one paw touching the side of the head in puzzled surprise. Expression: a TINY round O mouth, slightly raised inner brows, curious sympathetic and surprised, looking gently down, sweet and encouraging. No smile. No crying, no tears, no anger, no shame. Full entire character fills 94% of canvas with a small margin on all sides, no clipping. No punctuation, no lettering, no floating symbols, no stars, no sweat drops, no ground, no shadows on ground.

[PandaOops]
The usual two leaf sprout, green neckerchief and golden clasp as in the original. No hat or extra accessories.

[PandaGraduateOops]
A substantial black-indigo graduation mortarboard cap, flat square tilted top, rich gold piping, a thick golden tassel dangling at the right side near the ear, small golden button. Let a few green sprout tips peek from behind.

[PandaGlassesOops]
A pair of oversized ROUND warm amber tortoiseshell spectacles with chunky orange-brown rounded rims, shiny gold nose bridge, golden hinges, subtle glass highlights. CLEAR transparent lenses, absolutely preserve and show the eyes underneath. Keep the green sprout.

[PandaPartyOops]
A bright festive cone party hat with broad diagonal rainbow spiral stripes in turquoise, sunshine yellow, coral, lavender and a big fuzzy coral pompom at the tip. Keep a hint of sprout beside the hat.

[PandaCrownOops]
A deluxe shiny golden little king's crown with plump rounded points, gold pearl tips, one big ruby-red central gemstone and two turquoise gems. Sturdy, chunky, charming royal regalia. Some green sprout peeking out.

[PandaWizardOops]
A striking, rich violet-purple wizard hat with soft folded bent tip, gently curled wide brim, gold crescent moon and big golden stars, and a turquoise band with a small gold buckle. Cute and readable silhouette.

[PandaAstronautOops]
A highly legible astronaut space helmet. Crystal clear spherical bubble visor encases whole head including ears with subtle glossy cyan rim glints. Chunky white and space-blue ear modules with orange circles, a white collar with cobalt trim. Face and sprout very clear behind glass. Leave book, scarf and arms visible in front of the helmet or below.

[PandaSunglassesOops]
Chunky very cool glossy midnight-blue wayfarer sunglasses, rich cobalt blue-black mirrored opaque lenses with diagonal highlights. Black rims and small lightning yellow details on the temples. Preserve sprout, cheeks and smile. Keep both eyes fully covered by these opaque glasses.

[PandaPirateOops]
A playful sea captain pirate outfit. Dark navy rolled tricorne hat with bright gold trim, a gold anchor emblem centered on the front and a red bandana knotted at the side. A small black pirate eyepatch over just one eye, thin black strap. Other eye visible. No weapons, no skull. The eye patch stays over the eye on the viewer’s RIGHT as in the reference.

[PandaHeadphonesOops]
An unmistakable chunky luxury DJ headset in electric sky blue and deep royal blue, an arched padded headband going over head, large glossy circular earcups hugging the sides with tangerine-orange centers and glowing aqua concentric rings. Bright green sprout peeks through the arch.

[PandaLaurelOops]
An elegant victorious champion's classical Olympic golden laurel wreath circling the forehead. Two sweeping branches of large sculpted metallic gold laurel leaves rising from each temple and curving inward toward the sprout, two small emeralds. Open at top center, sprout visible.

[PandaBowtieOops]
A very prominent and generously wide scarlet red satin bow tie with two rounded loops and a red knot at its neck IN PLACE OF the lime green scarf. Add tailored dark navy tuxedo lapels with a crisp white shirt collar.
```
