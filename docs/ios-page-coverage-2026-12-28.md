# iOS 页面与功能覆盖表 · 2026 年 12 月 28 日

本表对照聪聪学堂原生 iOS 与多邻国 iOS 7.152.1。以 iPhone 14 Pro Max 为真机基准，模拟器只作补充。统计只含本轮 iOS，单独记录截图与测试断言。

**131 个页面或操作状态中，126 个有真机图，5 个仅有模拟器图。** 两侧均有图的项目中，43 个可比较同类任务，39 个只能借鉴局部交互。图册中同一任务的多个文件名合并为一行，优先列真机图名。这里的 131 项是预设检查清单，未涵盖产品全部可能状态。

### 怎么读

- 本轮图只表示有可查看的 PNG。测试断言结果单列在下面。截图不证明能点、没有遮挡、音频正确、性能达标或整段动画流畅。
- 多邻国参照中的“浅”“深”分别表示浅色和深色补拍，“原”表示原档案。两侧主题、语言或学习阶段不同时，只比较信息层级和操作位置。
- ＊ 表示教材、儿童保护或本产品特有的交互要求，依据本次样本分类，不能据此推论对方整个产品没有类似功能。“无”表示未取得适合的参照。
- P0 优先复核学习路径、误操作、隐私或数据风险。P1 影响理解及操作效率。P2 主要影响表现细节。优先级表示复核顺序，不表示已经复现缺陷。

## 测试证据

按测试类与方法去重，重跑取最后一次有结论的记录。签名版启动与多邻国观察单独记录，表中只统计聪聪独立测试版与模拟器。以下按用例列出，具体断言见 [UI 测试目录](../apps/mobile/ChinaTextbookStudyUITests)。报告中使用的测试启动参数可能指定课本、进度、静音或预置入口，不能证明未经预置的生产环境也已全链路跑通。

|测试类与用例|真机|模拟器|
|---|---|---|
|`CoachUITests testGuidedSecondAttemptAndDifferentMistake`|通过|通过|
|`CoachUITests testParentReportUsesFirstAttemptOnly`|通过|通过|
|`CoachUITests testRevealExplanationOnRequest`|通过|通过|
|`CoachUITests testToolsAndOneShotPlayback`|通过|通过|
|`CoachUITests testTransferPracticeKeepsScheduledReview`|通过|通过|
|`ExperiencePassTests testAdditionalInteractionBoards`|通过|通过|
|`ExperiencePassTests testClaimAndLeagueNavigation`|通过|通过|
|`ExperiencePassTests testFittingRoomDoesNotBuyWhileBrowsing`|通过|通过|
|`FeedbackVisibilityUITests testFirstLessonShowsGradedChoicesAndExplainsFirstLossOnly`|通过|通过|
|`FeedbackVisibilityUITests testShapeReviewSupportsTapAndNeverShowsHeartLoss`|通过|通过|
|`FirstRunJourneyUITests testSaveResumeRetryFinishAndReview`|通过|通过|
|`LayoutUITests testDarkAppearancePreferenceRenders`|通过|通过|
|`LearningExperienceUITests testContinueOpensNextLessonWithoutReturningToHome`|未跑|通过|
|`LearningExperienceUITests testCountAndUndoDoesNotSubmitAnAnswer`|通过|通过|
|`LearningExperienceUITests testInstalledChineseReleaseReadingJourney`|通过|通过|
|`LearningExperienceUITests testLargeTypeKeepsLessonActionsReachable`|通过|通过|
|`LearningExperienceUITests testMapFocusReturnsToLearningAfterReview`|通过|通过|
|`LearningExperienceUITests testNumberTrackDragAndStepGradeTogether`|通过|通过|
|`LearningExperienceUITests testSchoolFloorSelectionAndNarration`|通过|通过|
|`LearningExperienceUITests testSplitBeadsAndBuildRoof`|通过|通过|
|`LearningExperienceUITests testUnitAndBookEndOfferAnImmediateWayForward`|通过|通过|
|`LearningExperienceUITests testWrongAnswerFlowsIntoScheduledReview`|通过|通过|
|`QuestionFlowTests testNewPracticeBoards`|通过|通过|
|`QuestionFlowTests testRecallBeforeOptions`|通过|通过|
|`ResourceCenterTests testManagerEntrySearchAndQueue`|通过|通过|
|`ResourceCenterTests testPauseAndResumeFromTasks`|未跑|通过|
|`ScreenshotTests testCaptureMainScreens`|通过|通过|
|`ScreenshotTests testLockedLessonExplainsHowToUnlockWithoutStarting`|通过|未跑|
|`StoreReadinessUITests testBackupSharingNeedsCorrectParentalApprovalAndCanBeCancelled`|未跑|通过|
|`StoreReadinessUITests testMicrophonePermissionWaitsForParentAndCancelKeepsReaderUsable`|通过|通过|
|`StoreReadinessUITests testPrivacyIsReadableOfflineAndOnlineLinkRequiresParent`|通过|通过|
|`StoreReadinessUITests testReminderPermissionIsNotRequestedBeforeParentalApproval`|通过|通过|
|`SurfaceConsistencyUITests testBookCatalogueAndBookPathUseTheSameNavigationPolicy`|通过|通过|
|`SurfaceConsistencyUITests testBookPickerAndChestKeepTheirControlsInsideTheSheet`|通过|通过|
|`SurfaceConsistencyUITests testEveryLessonResultStageKeepsActionsVisibleAndClaimTargetsTheProfileTab`|通过|通过|
|`SurfaceConsistencyUITests testGuideHasVisiblePreviousAndNextActions`|通过|通过|
|`SurfaceConsistencyUITests testHomeStatisticSheetsAndDailyGoalUseReachableDocks`|通过|通过|
|`SurfaceConsistencyUITests testJumpBriefingFeedbackAndQuitUseTheSameControls`|通过|通过|
|`SurfaceConsistencyUITests testLargeTypeGuideAndResultKeepTheirBottomActionsVisible`|通过|通过|
|`SurfaceConsistencyUITests testLessonSettingsAndQuestionReportHaveTheSamePinnedDismissAction`|通过|通过|
|`SurfaceConsistencyUITests testReadingLibrariesKeepNavigationAndStoriesUseSharedFeedback`|通过|通过|
|`SurfaceConsistencyUITests testRenameActionsStayAboveTheKeyboardAndPreviewUsesTheSameDock`|通过|通过|
|`SurfaceConsistencyUITests testReviewFeedbackAndCompletionHavePinnedActions`|通过|通过|
|`SurfaceConsistencyUITests testSettingsReportsAndAchievementSharingRemainConsistent`|通过|通过|
|`SurfaceConsistencyUITests testUnlockedLeagueHasTheSameNavigationAndReadingWidth`|通过|通过|
|`SurfaceConsistencyUITests testZeroHeartsGateKeepsRefillAndDismissVisible`|通过|通过|
|`WorkshopTests testLessonRetryAndElimination`|通过|通过|
|`WorkshopTests testWorkshopFromMap`|通过|通过|

本轮部分用例对旧教材首题及答题顺序有依赖。楼层、拆珠、屋顶、星星点数和连续选择题组改用仅在 DEBUG 使用的固定样例。数轴使用实际题目，朗读也验证了新版课桌题，下载暂停与续传使用临时模拟器。未列用例均不作通过声明。尤其要区分“未请求系统权限”与“已经成功录音”，以及“可打开商店”与“购买成功”。

## 需要单独授权的操作

- 多邻国已有账号只获准完成一节免费课，其中一次故意答错。另开课程、消耗体力或宝石、改变账户或学习设置、实际开通试用或付费均需另行确认。不能用套餐页面截图推断购买、扣款或取消成功。
- 本机申请麦克风、真实录音、启用系统通知、打开受家长保护的外部链接，需要按家长确认和系统授权流程独立验证。当前页面证据不代表允许操作。
- 对真实学习存档做重置、导入覆盖、iCloud 恢复，或对外发送备份、题目反馈及分享卡，需明确授权。优先用隔离测试数据验证恢复和取消。

## 首次使用

|功能与图册键|本轮图|多邻国参照|优先级|体验差异与待验点|
|---|---|---|---|---|
|打开应用<br>`signed-launch`|真机|同类 · 浅 `opening`|P1|标识和角色建立第一印象，需单测资源解压到第一颗可点星星的冷启耗时。|
|欢迎见面<br>`welcome`|真机|局部 · 原 `return`|P1|新用户先看熊猫与免注册说明，参考是老用户回流，不能据此比较新客转化。|
|初选课本 ＊<br>`book-selection`|真机|局部 · 原 `source_pick`|P0|同屏选学制、年级、学科与版本。改年级后要重新确认匹配的课本，层级多于选语言。|
|每日目标<br>`goal`|真机|局部 · 原 `daily`|P1|把每日学习量换算成题数和经验值，需验证儿童能否理解 50 XP 对应约 5 题。|
|学习提醒 ＊<br>`reminder`|真机|无|P1|暂不开启为主操作，默认时间醒目。与首次授权属于两步。|
|提醒前家长确认 ＊<br>`store-reminder-parental-gate`|真机|无|P0|家长确认挡住系统授权。取消要回到课程，不能丢之前选项。|

## 首页与路线

|功能与图册键|本轮图|多邻国参照|优先级|体验差异与待验点|
|---|---|---|---|---|
|学习地图<br>`01-home-path`|真机|同类 · 浅 `landing`|P0|有课文、故事、教具和底部继续键，首颗星星与固定按钮形成两个入口。|
|首次进入地图<br>`journey`|真机|同类 · 浅 `landing`|P1|首访应看清从单元横幅到课名再到节点的顺序，验证手指是否容易误点阅读入口。|
|跨单元路线<br>`map`|真机|同类 · 浅 `finalMap`|P1|单元交界处横幅、旗帜和锁定课并列。补测快速上滑后的回当前位置。|
|课程预览<br>`02-start-popup`|真机|同类 · 浅 `activeNode`|P0|星星下展开卡片，显示课名、节次和经验值。检查底部节点弹层是否随地图移入可见区。|
|触碰锁定课<br>`locked-lesson`|真机|同类 · 浅 `lock`|P1|锁定提示指向该节点，不弹出开课按钮。检查提示自动消失与滚动。|
|中断后回首页<br>`paused-home`|真机|局部 · 原 `retMap`|P0|需要同时解释已完成题数和下一个动作，参考回程地图展示的是课后进度。|
|继续做题<br>`resume`|真机|局部 · 原 `repeat`|P0|课中续学恢复原题，参考为重做错题。只比较重新进入时的上下文提示。|
|暂停与退出 ＊<br>`pause`|真机|无|P0|已做题时确认保存并退出，另测零进度退出与重开覆盖提示。|
|下一课位置<br>`next-lesson`|真机|同类 · 原 `retMap`|P0|做完一课后回到下个节点，完成标识和当前位置应能脱离颜色识别。|
|直接进入下一课<br>`direct-next`|模拟|局部 · 原 `retNode`|P1|直接打开下一课，参考先回路线再点课。需要保留新课标题提示。|
|打开宝箱<br>`audit-chest-closed`|真机|无|P2|宝箱存在独立面板，关注目标按钮和关掉面板的距离。|
|领取宝石<br>`audit-chest-opened`|真机|无|P1|开启后的宝石数应与余额一致，补测快速连点与重复进入。|
|大字首页<br>`upgrade-large-type-home`|真机|同类 · 浅 `landing`|P1|统计栏和继续按钮会同屏增长，补测最大辅助字号下的截断。|
|深色首页<br>`dark-mode-home`|真机|局部 · 深 `darkLanding`|P1|对照仅能核对暗色层次，补测跟随系统切换和恢复滚动位置。|

## 书架与单元

|功能与图册键|本轮图|多邻国参照|优先级|体验差异与待验点|
|---|---|---|---|---|
|换一本书<br>`audit-book-picker`|真机|同类 · 浅 `courseMenu`|P1|切换面板还承担下载管理，比顶部课程菜单多出学制、科目和版本。|
|年级书架<br>`audit-book-catalogue`|真机|同类 · 浅 `coursePicker`|P1|同册多版本同屏时，年级、学制与修订年份都要可辨。|
|课本路线<br>`audit-book-path`|真机|同类 · 浅 `sectionList`|P1|课本详情包含章节进度，核对已学单元回看与未解锁单元入口。|
|下载管理 ＊<br>`downloads`|真机|无|P0|支持搜索、任务和离线清单，补测弱网失败、校验失败及重试后资源可用性。|
|下载中断 ＊<br>`paused-download`|模拟|无|P0|暂停态和失败态的主操作应不同，重启后需核对进度与已下载内容。|
|单元手册 ＊<br>`audit-guide-first`|真机|同类 · 浅 `guidenative`|P1|按概念、口诀、易错点组织，朗读键需准确对应段落。|
|手册翻页 ＊<br>`audit-guide-next`|真机|局部 · 原 `guidetap`|P1|翻课替代词句原位释义，翻页后需检查旧音频停止与页码更新。|
|大字手册 ＊<br>`audit-large-guide`|真机|同类 · 浅 `guidenative`|P1|公式与固定翻页键竞争高度，最大字号下需逐页验证。|
|跳级说明<br>`audit-jump-briefing`|真机|同类 · 原 `jumpOffer`|P1|显示题数、通过门槛、红心与可重试规则，参考只对照挑战邀请。|
|挑战反馈<br>`audit-jump-feedback`|真机|局部 · 原 `correct`|P1|延用普通判题栏，参考来自常规课，尚缺通过与未通过结局对照。|
|退出挑战<br>`audit-jump-quit`|真机|无|P1|确认退出时要明确本轮成绩及路线是否保留。|

## 首课与作答

|功能与图册键|本轮图|多邻国参照|优先级|体验差异与待验点|
|---|---|---|---|---|
|课前讲解 ＊<br>`lesson-preview`|真机|局部 · 原 `newWord`|P0|单独预讲多一步，先展示可点数的方法，再按需展开教材说明。|
|观察课桌 ＊<br>`desk-initial`|真机|同类 · 原 `q1`|P0|教室插画支持点数，下方数字才提交。需验证不读说明时能否发现桌子可点。|
|复习前的点数题 ＊<br>`question`|真机|同类 · 原 `q1`|P1|同一学科有点图与填数两类操作，题干需说明本次提交方式。|
|已点数的课桌 ＊<br>`desk-counted`|真机|局部 · 原 `picked`|P1|序号记录自己的点数顺序，与答题选择分开。建议复查绿色标记是否像判对。|
|点数判对<br>`desk-feedback`|真机|同类 · 原 `correct`|P0|判定、解释、朗读与小旗同屏，继续键需与检查键对齐并露出最后一排选项。|
|旗帜位置 ＊<br>`flags`|真机|局部 · 原 `q2b`|P1|图形区分旗帜，位置题还要看起点与方向。补测非颜色辨识。|
|知识引入<br>`02b-knowledge-intro`|真机|局部 · 原 `reentry`|P1|作为课前独立入口，需验证首次出现与再次进入的节奏。|
|课堂题目<br>`03-lesson-question`|真机|同类 · 原 `q1`|P0|课名、完成数、教具和双速朗读占用题干上方空间，参考顶栏更少。|
|判断正确<br>`04-lesson-feedback`|真机|同类 · 原 `correct`|P0|绿色反馈包含具体解析，长文本可滚动，需确认按钮不随解析移动。|
|数学配对<br>`math-pairs`|真机|同类 · 原 `q10`|P0|长句配对有点读和连线，行高更易分化。留意左右列末行可见性。|
|完成一对<br>`matched-first`|真机|同类 · 原 `firstpair`|P0|已配项保留原位并用数字与连线标记，参考弱化已配项。检查连线有无压住文字。|

## 提示与订正

|功能与图册键|本轮图|多邻国参照|优先级|体验差异与待验点|
|---|---|---|---|---|
|首次出错 ＊<br>`first-error`|真机|同类 · 原 `error`|P0|蓝色方法提示允许再试，不直接泄露答案。参考首次错即给答案，两种反馈目的不同。|
|订正成功<br>`corrected`|真机|同类 · 原 `fixed`|P0|订正成功保留再练标识，首答正确率和最终完成度分开表达。|
|分步提示 ＊<br>`authored-hint`|真机|局部 · 原 `tapHint`|P1|提示以分步半屏展开，原题可能只剩上半段。验证返回后选择保持。|
|引导订正 ＊<br>`guided-correction`|真机|局部 · 原 `explain`|P0|方法提示下可选看解析或免扣心重试，两条路径需各验一次。|
|首次判错 ＊<br>`feedback-first-miss`|真机|同类 · 原 `error`|P0|回显刚选的数字，说明红心变化。首次错误和揭晓答案不能混为同一状态。|
|再次判错 ＊<br>`feedback-retry`|真机|局部 · 原 `repeat`|P0|再次失误同时标出正确项、错误项与扣心规则，参考为重新出题。|
|末行与反馈<br>`feedback-bottom-row`|模拟|同类 · 原 `error`|P0|末排与底栏的净间距要靠位置断言核对，首题有断言仍需覆盖长题。|
|排除选项 ＊<br>`elimination-start`|真机|局部 · 原 `q4`|P1|排除模式点击会去掉候选项，常规题点击会选择。先验证指令是否消除误解。|
|排除后重选 ＊<br>`elimination-recovery`|真机|局部 · 原 `picked`|P1|检查取消排除后提交键、保留项和颜色能否同步复位。|
|订正前提示<br>`retry-notice`|真机|局部 · 原 `q12`|P1|复现前提示要交代隔几题再练，区分本轮立即订正。|
|重试成功<br>`retry-success`|真机|同类 · 原 `fixed`|P1|回答正确后验证重试标记、连对数和奖励是否只出现一次。|
|大字反馈<br>`upgrade-large-type-feedback`|真机|同类 · 原 `correct`|P0|辅助字号下长解析需独立滚动，主操作持续可达。|

|大字课堂设置<br>`audit-lesson-settings-large`|真机|局部 · 原 `settingsMenu`|P1|课内快捷设置只管声音与触感，关闭后应回到同一道题。|
|大字题目报错 ＊<br>`audit-question-report-large`|真机|无|P1|报错需强调仅保存在本机，核对大字选项及取消路径。|

## 教具与专项练习

|功能与图册键|本轮图|多邻国参照|优先级|体验差异与待验点|
|---|---|---|---|---|
|拼图说明 ＊<br>`shape-review-instructions`|真机|无|P1|提供点击和长按拖动两种拼图方式，两种操作应落在同一目标框。|
|拼图反馈 ＊<br>`shape-review-feedback`|真机|无|P0|收起拼图场景后保留答案卡上的对错标记，复习不应出现扣心提示。|
|草稿纸 ＊<br>`tool-0`|真机|无|P1|手写区加入撤销和清空。真机手写延迟、多次撤销与误清空仍需人手检验。|
|计数积木 ＊<br>`tool-1`|真机|无|P1|实物和总数同步，检查连续增减时触觉是否过频。|
|数轴 ＊<br>`tool-2`|真机|无|P1|刻度、指针和步进并存，需实测手指遮挡与端点吸附。|
|分数 ＊<br>`tool-3`|真机|无|P1|同时修改总份数与已涂数量，需检查分母变化后旧选区。|
|圆柱 ＊<br>`tool-4`|真机|无|P2|三维旋转可观察侧面和底面，截图无法验证手势惯性或帧率。|
|长方体 ＊<br>`cuboid`|真机|无|P2|相邻面需在浅色背景分开，补测切换立体图形后的视角。|
|变式练习 ＊<br>`variant`|真机|局部 · 原 `repeat`|P1|同一知识点换题，参考重复原题。核对练变式后原复习计划不消失。|
|动手数学 ＊<br>`workshop`|真机|无|P1|从地图进入独立演练，需先说明可练习且不计正式课成绩。|
|实物点数 ＊<br>`workshop-count`|真机|无|P1|点实物和选择答案分两步，检查重复点按可否撤销。|
|比较数量 ＊<br>`workshop-compare`|真机|无|P1|两组数量与选择项要对齐，错选时保留原图方便核对。|
|平均分 ＊<br>`workshop-share`|真机|无|P1|观察平均分前后余数、每份数量及重摆入口。|
|讲解场景 ＊<br>`audit-talking`|真机|无|P1|任务是核对熊猫讲话与真实朗读状态，静态口型不能证明同步。|
|楼层场景 ＊<br>`audit-floor`|真机|无|P1|楼层从下往上读，核对第几层与层数的区别。|
|专项复习 ＊<br>`audit-focus`|真机|局部 · 浅 `practiceNew`|P1|路线上的定向练习与全量复习不同，完成应回当前路线。|
|位置练习 ＊<br>`audit-track`|真机|无|P1|数字位置可以拖动或步进，两种方式要得到同一判题值。|
|拆分练习 ＊<br>`audit-split`|真机|无|P1|拆珠操作同步到输入框，需核对取消、拖动与清空。|
|图形练习 ＊<br>`audit-house`|真机|无|P1|给房屋装屋顶，补测拖放偏出目标框和点击替代路径。|
|点数星星 ＊<br>`audit-count`|真机|无|P1|星星点亮只记录观察进度，不能替用户提交答案。|
|摆出相同数量 ＊<br>`math-count`|真机|无|P0|上方数星与下方摆圆片分别计数，重摆与检查应清晰区分。|
|辨认方向 ＊<br>`ux-direction`|真机|无|P1|方位取决于人物朝向，箭头需与文字共同指明已选方向。|
|等值算式 ＊<br>`ux-sums`|真机|无|P0|等值算式需要多选，必须交代选几项并支持取消。|
|选词填空<br>`ux-cloze`|真机|同类 · 原 `wordbuild`|P1|把词放入空格有上下文约束，参照词块原位与撤回反馈。|
|按数位组数 ＊<br>`ux-place`|真机|无|P1|百十个位的加减控件必须和数字垂直对齐。|
|数字键盘作答 ＊<br>`recall`|真机|无|P0|先唤起数字键盘，按需展开候选项。清空和退格都不能误提交。|
|选字填空<br>`ux-type`|真机|局部 · 原 `wordbuild`|P1|汉字组词存在重复字符，验证取回一个字后原位置与顺序。|
|比较大小<br>`ux-compare`|真机|局部 · 原 `q4`|P1|比较符号本身很小，需核对整张选项卡均可点。|
|听音配对<br>`ux-listen`|真机|同类 · 原 `q6`|P1|实为听音配对。需区分试听、重复播放、显示单词和真正选择。|
|拼写<br>`ux-spell`|真机|同类 · 原 `wordbuild`|P1|拼写中重复字母需独立占位，撤回不能移错同名字母。|
|汉字拼放<br>`ux-tile`|真机|局部 · 原 `wordbuild`|P1|单个字块放入目标框，需验证移回与替换。|
|标点选择 ＊<br>`ux-punctuation`|真机|局部 · 原 `picked`|P1|小标点由大卡片承接触控，检查全角标点在选中后仍清晰。|

## 结算与复习

|功能与图册键|本轮图|多邻国参照|优先级|体验差异与待验点|
|---|---|---|---|---|
|学习结算<br>`result`|真机|同类 · 原 `result`|P0|以首答正确率、经验和宝石替代用时，下一课与再练错题两个入口有竞争。|
|单课成绩<br>`audit-lesson-result`|真机|同类 · 原 `result`|P1|高分与有错两种结算要分别核对星级与首答分，避免把订正后当成满分。|
|任务奖励<br>`audit-lesson-rewards`|真机|局部 · 浅 `questNew`|P1|任务奖励可以展开，核对展开状态及去个人中心后是否定位正确。|
|大字结算<br>`audit-large-result`|真机|同类 · 原 `result`|P1|大字时三项成绩和长课名容易挤压下一步。|
|下次复习 ＊<br>`tomorrow`|真机|局部 · 原 `afterMistakes`|P0|已会做与明天再练同时出现，需让孩子理解为何还在错题本。|
|错题本<br>`05-review`|真机|同类 · 浅 `practiceNew`|P1|空错题本只引导继续学习，参考有更多独立专项入口。|
|今日复习<br>`review`|真机|同类 · 浅 `practiceNew`|P1|今日待练数、重点技能和复习补心规则争夺首屏空间。|
|待复习<br>`upgrade-review-due`|真机|同类 · 原 `afterMistakes`|P1|到期条目与错题总量要分清，补测跨日及零到期。|
|复习解释<br>`audit-review-feedback`|真机|局部 · 原 `error`|P0|复习使用正式课同款反馈，但不扣心，需将规则与判定一起呈现。|
|复习结束<br>`audit-review-result`|真机|局部 · 原 `result`|P1|复习终点可回错题本或去下一课，补测无下一课时的替代动作。|
|单元完成<br>`end-of-unit`|真机|局部 · 原 `retMap`|P0|单元结束后的下一单元入口需区别于原地重做。|
|全册完成<br>`end-of-book`|真机|局部 · 浅 `sectionList`|P0|最后一课结束需给出换书或复习出口，防止停在无效下一课。|

## 阅读与故事

|功能与图册键|本轮图|多邻国参照|优先级|体验差异与待验点|
|---|---|---|---|---|
|课文听读 ＊<br>`audit-reading-navigation`|真机|无|P1|有篇目搜索、筛选和阅读状态，补测无匹配与未下载。|
|阅读课文 ＊<br>`upgrade-passage-reader`|真机|无|P1|逐句播放、全文与跟读共用文本区，补测长文自动滚动和中途停播。|
|故事列表 ＊<br>`audit-stories-navigation`|真机|无|P1|故事标题、题材图标与完成标记同屏，需核对不同科目高密度列表。|
|阅读故事 ＊<br>`audit-story-reader`|真机|无|P1|阅读后再进入测验，核对停播、原文回看和未读完退出。|
|故事配对 ＊<br>`audit-story-match`|真机|同类 · 原 `q10`|P1|故事句子比词汇长，配对时要容纳换行和重新选择。|
|故事排序 ＊<br>`audit-story-order`|真机|同类 · 原 `wordbuild`|P1|排长句较词块更占高度，撤回按钮需始终可找到。|
|故事反馈 ＊<br>`audit-story-feedback`|真机|局部 · 原 `wordcorrect`|P1|查看原文证据比单纯判对错多一层，需保持继续按钮可达。|
|故事完成 ＊<br>`audit-story-result`|真机|局部 · 原 `result`|P1|结算提供回看与完成，核对成绩、首次经验和重复阅读。|

## 个人与奖励

|功能与图册键|本轮图|多邻国参照|优先级|体验差异与待验点|
|---|---|---|---|---|
|个人中心<br>`07-profile`|真机|无|P1|顶部角色和周报占高，任务与设置分散。没有选取对方个人资料作对照。|
|结算后查看任务<br>`audit-result-profile-navigation`|真机|同类 · 浅 `questNew`|P1|任务放在个人中心，参考有独立任务页。需核对领取后角标同步。|
|排行榜 ＊<br>`audit-league-unlocked`|真机|局部 · 原 `league`|P1|本机模拟学伴榜对照对方未解锁页，只能看参赛条件与段位层次。|
|成就墙<br>`audit-achievements`|真机|同类 · 原 `badges`|P1|徽章与领取按钮同列，须让已解锁、待领取和未达成三态可辨。|
|分享成就卡<br>`audit-achievement-share`|真机|无|P2|分享卡只预览内容和领取状态，真实发送另计。|
|领取成就奖励<br>`receipt`|真机|无|P1|领奖后展示本次收入及余额，补测连点防重复领取。|
|商店<br>`06-shop`|真机|同类 · 浅 `shopD`|P1|商品分类、宝石余额和角色试穿共存，参考含订阅，不能类比付费转化。|
|装扮预览<br>`audit-cosmetic-preview`|真机|无|P1|预览动作应不改当前装备，购买前要看清还差多少宝石。|
|角色装扮<br>`outfits`|真机|无|P2|试穿、已拥有和正在使用应由文字及标记共同传达。|
|试穿确认<br>`fitting`|真机|无|P0|确认操作标明宝石价格，取消不应扣款或改装扮。|
|宝石余额<br>`audit-sheet-gems`|真机|局部 · 浅 `shopLower`|P1|弹层区分持有数量和可兑换选项，检查返回商店后的余额。|
|红心不足<br>`audit-zero-hearts`|真机|局部 · 浅 `energyStable`|P0|红心耗尽与对方体力机制不同，补心、等待和关闭路径需平衡。|
|每日目标调整<br>`audit-sheet-goal`|真机|无|P1|目标调整与今日进度同屏，改变目标后环形进度需同步。|
|连胜日历<br>`audit-sheet-streak`|真机|同类 · 原 `streakView`|P1|周历与补卡、护盾同屏，需区别主动补卡与自动保护。|
|红心详情<br>`audit-sheet-hearts`|真机|局部 · 浅 `energyStable`|P1|用心数和倒计时替代体力条，补测满心、等待、恢复瞬间。|

## 设置与家长

|功能与图册键|本轮图|多邻国参照|优先级|体验差异与待验点|
|---|---|---|---|---|
|设置<br>`audit-settings`|真机|同类 · 原 `settingsMenu`|P1|外观、提醒、声音、下载和数据分组较多，验证常用静音入口。|
|已报告的问题 ＊<br>`audit-reports`|真机|无|P1|页面列出本机已报告的问题。核对空态、本机保存及导出说明。|
|七天趋势 ＊<br>`report`|真机|无|P1|学情趋势区分首答和订正，缺少历史成绩时不能绘成零正确率。|
|更改昵称<br>`audit-rename-keyboard`|真机|无|P1|12 字限制及保存、取消要在键盘上方可见。|
|录音前家长确认 ＊<br>`store-microphone-parental-gate`|真机|无|P0|先家长确认，再申请系统权限。取消后必须仍可朗读。|
|离线隐私说明<br>`store-offline-privacy`|真机|局部 · 原 `settingsBottom`|P0|参考仅为设置页入口。核对离线政策完整性和外链前家长确认。|
|分享前确认 ＊<br>`store-parental-share-gate`|模拟|无|P0|存档、问题列表与成就卡的内容不同，确认页需明示发送范围。|
|分享预览 ＊<br>`store-approved-share`|模拟|无|P0|经确认可显示系统分享面板，仍需独立验证取消返回，不能据此认定已发送。|

iPhone 配置只支持竖屏，横屏反馈用例限定 iPad。横屏不计入本表的 iPhone 覆盖范围。

## 图册之外仍待验证的产品功能

|功能|优先级|差异与实测缺口|
|---|---|---|
|五个底部标签与角标|P1|学习、排行、错题本、商店、我的各自保留导航。补测重复点标签、角标清零和多次返回。|
|首次资源准备、空书架、失败重试、更新提示|P0|需要计时首启解包到可操作。另验离线、跳过版本、无法打开 App Store 和恢复。|
|下载队列与版本升级|P0|已在模拟器暂停教材下载、重新打开任务并续传至完成。仍需覆盖切换网络、校验异常、升级和清理共享音频。|
|八类原题与十四种练习模式|P0|判断、选择、配对、组句有代表状态。数值填空、计算、文本填空、应用题仍需分别覆盖长文本、键盘、负数、小数、分数、单位和输入纠错。练习模式按上表分项，不把同一底层判题器视为所有题均通过。|
|考试、连对、周末双倍、关卡与跨日奖励|P1|补测连对中断、奖励叠加、每日见面礼、护盾消耗、补卡及排行榜周结。验证重复进入不重复发奖。|
|复习排期和练习结束|P0|需跨日核验错题到期、专项与变式入口、单元及全册结束、退出后续学。|
|朗读与跟读|P0|补测单句高亮、慢速、耳机切换、来电打断、录音失败重试、原音与本人回放及退出删除临时录音。|
|角色、装扮与商店|P1|预览不等于购买。补测余额不足、装备持久化、切主题后的答题样式。|
|设置与学习记录|P0|提醒时间、声音与触感、已报告问题导出、云端提示及覆盖取消均需独立动作验证。|
|无障碍与动态|P1|检查 VoiceOver 焦点、最大字号、减少动态效果与非颜色提示。按开课、选择、判题、奖励、返回地图逐段看原片，再在手持设备上确认触感与声音。|

## 复核入口

本机图册位于 ~/UX-Archive/Congcong-iOS-Light-20261228/index.html，动作回放见同目录 motion.html。按表中图册键检索原始图。图册仅在本机，私有原片单独存放。代码边界见 [导航](../apps/mobile/ChinaTextbookStudy/App/Navigation.swift)、[功能页面](../apps/mobile/ChinaTextbookStudy/Features)、[题型定义](../apps/mobile/ChinaTextbookStudy/Models/CoreTypes.swift) 和 [交互模式](../apps/mobile/ChinaTextbookStudy/Domain/Grade.swift)。
