# 聪聪学堂逐册核对 · 2026-12-22

以 [官网目录](https://d3nmsqi4n72idj.cloudfront.net/data/index.json) 和 [v1.8.3 发布清单](https://github.com/wuwangzhang1216/congcong-school/releases/download/v1.8.3/manifest.json) 为准。按项目声明的学制与科目，当前 71 册常规课程齐全。另有 14 册旧版兼容，不能重复计入当前覆盖。

|范围|教材|常规课|常规题|挑战|挑战题|听读篇/组|故事|
|---|---:|---:|---:|---:|---:|---:|---:|
|六三制当前|45|2321|14397|277|3201|791|224|
|五四制当前|26|1585|9510|244|1464|375|0|
|当前合计|71|3906|23907|521|4665|1166|224|
|旧版兼容|14|574|3978|114|1710|151|60|
|全部|85|4480|27885|635|6375|1317|284|

## 需要留意的内容

- 六三制数学、语文、科学覆盖一至六年级，PEP 英语覆盖三至六年级，均有上下册。五上另有精通版。五四制数学、科学覆盖一至五年级，英语覆盖三至五年级，均有上下册。[五四制目录](five-four-2026-10-27/README.md)未收录语文。两个学制都没有一、二年级英语。
- [二上数学 2026](https://d3nmsqi4n72idj.cloudfront.net/book/g2up-2026/) 6 单元和 2 个实践主题均无挑战，28 课、168 题符合[该版说明](issue-25-2026-math.md)。若要求所有教学单元都有挑战，尚差 6 组。五上精通英语 6 单元均有挑战，2 节复习未另设挑战。
- [五下 PEP 英语第四单元挑战](https://d3nmsqi4n72idj.cloudfront.net/lesson/english-g5down/english-g5down-u4-exam/) 题目 ID 11 的第一、第三选项都是 `nineth`，官网 JSON 也已确认。建议替换一个干扰项并同步音频。
- 99 道常规题、26 道挑战题共 268 个选项没有独立音频，主要为标点和符号。四上科学第三单元第 12 课 ID 89 的 “D. ℃” 也在其中。详见下方定位表。原始文本另有 181 个字段含控制字符，项目有[公式兼容处理](../packages/core/src/mathSegments.ts)，未逐题确认显示效果。
- 1,317 篇/组听读中 1,311 组有原页。[精通五上](issue-62-jingtong-2026.md)只提供 6 组词汇，无整册课文、歌曲和原页。284 篇故事中 60 篇挂在旧版二、三、五上语文及三上英语，当前对应新版未直接挂载，五四制及精通版也没有配套故事。
- 本地 `apps/web/public/data` 与 `apps/web/out/data` 的索引均为 44 册、2,356 课、15,117 道常规题。前者只有 30 个当前版 ID 和 14 个旧版 ID，缺 15 个六三制当前版和全部 26 个五四制版本。直接用本地旧资源构建有内容回退风险。未覆盖本地资源。

## 核对方法与边界

发布包 data.zip 与 files.jsonl 的 SHA-256 符合清单，5,252 个数据文件逐个校验通过。逐册核对课程数、课时归属、题数、知识讲解、题干、答案、解析及听读句子。每节常规课至少 6 道题。表中目录项含实践、复习等，可能多于教材标注的教学单元数。

沿用仓库 site-integrity.py 的结构规则，临时调整六三制当前册数为 45，加入挑战题，按发布清单的安装路径检查引用。全部 35,486 题（含 1,226 道故事题）有题干和解析音频引用，12,568 项非空讲解文本及 23,051 个听读和故事句子有对应音频引用。176,790 个音频、2,171 个原页图、284 个故事图引用均能匹配清单中非空文件。

官网索引与发布包逐字节一致。逐册请求大纲、首课 JSON、教材页和首课页，340 项均通过，JSON 与发布包一致，页面返回 HTML。未在线逐个播放媒体或操作全部页面，未逐页对照纸质教材或审定答案正确性。

## 六三制当前版

|年级|科目|册次|官网教材 ID|目录项|常规课|常规题|挑战|挑战题|听读|故事|本地同 ID|
|---|---|---|---|---:|---:|---:|---:|---:|---:|---:|---|
|1|数学|上册|[g1up-2026](https://d3nmsqi4n72idj.cloudfront.net/book/g1up-2026/)|7|38|228|7|42|0|0|缺|
|1|数学|下册|[g1down-2026](https://d3nmsqi4n72idj.cloudfront.net/book/g1down-2026/)|8|38|228|8|48|0|0|缺|
|1|科学|上册|[science-g1up](https://d3nmsqi4n72idj.cloudfront.net/book/science-g1up/)|3|34|205|3|45|0|0|有|
|1|科学|下册|[science-g1down](https://d3nmsqi4n72idj.cloudfront.net/book/science-g1down/)|2|32|192|2|30|0|0|有|
|1|语文|上册|[chinese-g1up](https://d3nmsqi4n72idj.cloudfront.net/book/chinese-g1up/)|8|37|257|8|120|49|16|有|
|1|语文|下册|[chinese-g1down](https://d3nmsqi4n72idj.cloudfront.net/book/chinese-g1down/)|8|65|402|8|120|48|16|有|
|2|数学|上册|[g2up-2026](https://d3nmsqi4n72idj.cloudfront.net/book/g2up-2026/)|8|28|168|0|0|0|0|缺|
|2|数学|下册|[g2down-2026](https://d3nmsqi4n72idj.cloudfront.net/book/g2down-2026/)|7|41|246|7|42|0|0|缺|
|2|科学|上册|[science-g2up](https://d3nmsqi4n72idj.cloudfront.net/book/science-g2up/)|2|14|86|2|30|0|0|有|
|2|科学|下册|[science-g2down](https://d3nmsqi4n72idj.cloudfront.net/book/science-g2down/)|2|12|78|2|30|0|0|有|
|2|语文|上册|[chinese-g2up-2026](https://d3nmsqi4n72idj.cloudfront.net/book/chinese-g2up-2026/)|8|36|216|8|48|40|0|缺|
|2|语文|下册|[chinese-g2down](https://d3nmsqi4n72idj.cloudfront.net/book/chinese-g2down/)|8|82|504|8|120|44|16|有|
|3|数学|上册|[g3up-2026](https://d3nmsqi4n72idj.cloudfront.net/book/g3up-2026/)|9|29|174|9|54|0|0|缺|
|3|数学|下册|[g3down-2026](https://d3nmsqi4n72idj.cloudfront.net/book/g3down-2026/)|8|38|228|8|48|0|0|缺|
|3|科学|上册|[science-g3up-2026](https://d3nmsqi4n72idj.cloudfront.net/book/science-g3up-2026/)|3|24|144|3|18|0|0|缺|
|3|科学|下册|[science-g3down](https://d3nmsqi4n72idj.cloudfront.net/book/science-g3down/)|3|37|224|3|45|0|0|有|
|3|英语|上册|[english-g3up-2026](https://d3nmsqi4n72idj.cloudfront.net/book/english-g3up-2026/)|7|26|156|7|42|43|0|缺|
|3|英语|下册|[english-g3down](https://d3nmsqi4n72idj.cloudfront.net/book/english-g3down/)|6|42|292|6|90|25|12|有|
|3|语文|上册|[chinese-g3up-2026](https://d3nmsqi4n72idj.cloudfront.net/book/chinese-g3up-2026/)|8|35|210|8|48|35|0|缺|
|3|语文|下册|[chinese-g3down](https://d3nmsqi4n72idj.cloudfront.net/book/chinese-g3down/)|8|106|647|8|120|40|16|有|
|4|数学|上册|[g4up-2026](https://d3nmsqi4n72idj.cloudfront.net/book/g4up-2026/)|9|37|222|9|54|0|0|缺|
|4|数学|下册|[g4down](https://d3nmsqi4n72idj.cloudfront.net/book/g4down/)|10|40|284|10|150|0|0|有|
|4|科学|上册|[science-g4up](https://d3nmsqi4n72idj.cloudfront.net/book/science-g4up/)|3|63|378|3|45|0|0|有|
|4|科学|下册|[science-g4down](https://d3nmsqi4n72idj.cloudfront.net/book/science-g4down/)|3|54|324|3|45|0|0|有|
|4|英语|上册|[english-g4up](https://d3nmsqi4n72idj.cloudfront.net/book/english-g4up/)|6|105|639|6|90|26|12|有|
|4|英语|下册|[english-g4down](https://d3nmsqi4n72idj.cloudfront.net/book/english-g4down/)|6|66|420|6|90|27|12|有|
|4|语文|上册|[chinese-g4up](https://d3nmsqi4n72idj.cloudfront.net/book/chinese-g4up/)|8|55|348|8|120|46|16|有|
|4|语文|下册|[chinese-g4down](https://d3nmsqi4n72idj.cloudfront.net/book/chinese-g4down/)|8|133|807|8|120|46|16|有|
|5|数学|上册|[g5up-2026](https://d3nmsqi4n72idj.cloudfront.net/book/g5up-2026/)|9|51|306|9|54|0|0|缺|
|5|数学|下册|[g5down](https://d3nmsqi4n72idj.cloudfront.net/book/g5down/)|9|36|253|9|135|0|0|有|
|5|科学|上册|[science-g5up](https://d3nmsqi4n72idj.cloudfront.net/book/science-g5up/)|4|57|346|4|60|0|0|有|
|5|科学|下册|[science-g5down](https://d3nmsqi4n72idj.cloudfront.net/book/science-g5down/)|4|81|486|4|60|0|0|有|
|5|英语|上册|[english-g5up](https://d3nmsqi4n72idj.cloudfront.net/book/english-g5up/)|6|40|269|6|90|32|12|有|
|5|英语|上册|[english-g5up-jingtong-2026](https://d3nmsqi4n72idj.cloudfront.net/book/english-g5up-jingtong-2026/)|8|32|216|6|36|6|0|缺|
|5|英语|下册|[english-g5down](https://d3nmsqi4n72idj.cloudfront.net/book/english-g5down/)|6|69|434|6|90|36|12|有|
|5|语文|上册|[chinese-g5up-2026](https://d3nmsqi4n72idj.cloudfront.net/book/chinese-g5up-2026/)|8|36|216|8|48|39|0|缺|
|5|语文|下册|[chinese-g5down](https://d3nmsqi4n72idj.cloudfront.net/book/chinese-g5down/)|8|81|532|8|120|53|16|有|
|6|数学|上册|[g6up-2026](https://d3nmsqi4n72idj.cloudfront.net/book/g6up-2026/)|9|47|282|9|54|0|0|缺|
|6|数学|下册|[g6down](https://d3nmsqi4n72idj.cloudfront.net/book/g6down/)|6|23|162|6|90|0|0|有|
|6|科学|上册|[science-g6up](https://d3nmsqi4n72idj.cloudfront.net/book/science-g6up/)|4|46|277|4|60|0|0|有|
|6|科学|下册|[science-g6down](https://d3nmsqi4n72idj.cloudfront.net/book/science-g6down/)|4|36|219|4|60|0|0|有|
|6|英语|上册|[english-g6up](https://d3nmsqi4n72idj.cloudfront.net/book/english-g6up/)|7|143|860|7|105|34|14|有|
|6|英语|下册|[english-g6down](https://d3nmsqi4n72idj.cloudfront.net/book/english-g6down/)|5|110|660|5|75|26|10|有|
|6|语文|上册|[chinese-g6up](https://d3nmsqi4n72idj.cloudfront.net/book/chinese-g6up/)|8|46|312|8|120|46|16|有|
|6|语文|下册|[chinese-g6down](https://d3nmsqi4n72idj.cloudfront.net/book/chinese-g6down/)|6|40|260|6|90|50|12|有|

## 五四制当前版

|年级|科目|册次|官网教材 ID|目录项|常规课|常规题|挑战|挑战题|听读|故事|本地同 ID|
|---|---|---|---|---:|---:|---:|---:|---:|---:|---:|---|
|1|数学|上册|[g1up-54-qingdao](https://d3nmsqi4n72idj.cloudfront.net/book/g1up-54-qingdao/)|13|84|504|13|78|0|0|缺|
|1|数学|下册|[g1down-54-qingdao](https://d3nmsqi4n72idj.cloudfront.net/book/g1down-54-qingdao/)|14|89|534|14|84|0|0|缺|
|1|科学|上册|[science-g1up-54-qingdao](https://d3nmsqi4n72idj.cloudfront.net/book/science-g1up-54-qingdao/)|5|20|120|5|30|0|0|缺|
|1|科学|下册|[science-g1down-54-qingdao](https://d3nmsqi4n72idj.cloudfront.net/book/science-g1down-54-qingdao/)|5|20|120|5|30|0|0|缺|
|2|数学|上册|[g2up-54-qingdao](https://d3nmsqi4n72idj.cloudfront.net/book/g2up-54-qingdao/)|14|94|564|14|84|0|0|缺|
|2|数学|下册|[g2down-54-qingdao](https://d3nmsqi4n72idj.cloudfront.net/book/g2down-54-qingdao/)|14|111|666|14|84|0|0|缺|
|2|科学|上册|[science-g2up-54-qingdao](https://d3nmsqi4n72idj.cloudfront.net/book/science-g2up-54-qingdao/)|5|20|120|5|30|0|0|缺|
|2|科学|下册|[science-g2down-54-qingdao](https://d3nmsqi4n72idj.cloudfront.net/book/science-g2down-54-qingdao/)|5|20|120|5|30|0|0|缺|
|3|数学|上册|[g3up-54-qingdao](https://d3nmsqi4n72idj.cloudfront.net/book/g3up-54-qingdao/)|15|125|750|15|90|0|0|缺|
|3|数学|下册|[g3down-54-qingdao](https://d3nmsqi4n72idj.cloudfront.net/book/g3down-54-qingdao/)|15|128|768|15|90|0|0|缺|
|3|科学|上册|[science-g3up-54-qingdao](https://d3nmsqi4n72idj.cloudfront.net/book/science-g3up-54-qingdao/)|7|35|210|7|42|0|0|缺|
|3|科学|下册|[science-g3down-54-qingdao](https://d3nmsqi4n72idj.cloudfront.net/book/science-g3down-54-qingdao/)|7|34|204|7|42|0|0|缺|
|3|英语|上册|[english-g3up-54-luke](https://d3nmsqi4n72idj.cloudfront.net/book/english-g3up-54-luke/)|8|34|204|8|48|66|0|缺|
|3|英语|下册|[english-g3down-54-luke](https://d3nmsqi4n72idj.cloudfront.net/book/english-g3down-54-luke/)|7|30|180|7|42|55|0|缺|
|4|数学|上册|[g4up-54-qingdao](https://d3nmsqi4n72idj.cloudfront.net/book/g4up-54-qingdao/)|14|123|738|14|84|0|0|缺|
|4|数学|下册|[g4down-54-qingdao](https://d3nmsqi4n72idj.cloudfront.net/book/g4down-54-qingdao/)|12|105|630|12|72|0|0|缺|
|4|科学|上册|[science-g4up-54-qingdao](https://d3nmsqi4n72idj.cloudfront.net/book/science-g4up-54-qingdao/)|7|37|222|7|42|0|0|缺|
|4|科学|下册|[science-g4down-54-qingdao](https://d3nmsqi4n72idj.cloudfront.net/book/science-g4down-54-qingdao/)|7|33|198|7|42|0|0|缺|
|4|英语|上册|[english-g4up-54-luke](https://d3nmsqi4n72idj.cloudfront.net/book/english-g4up-54-luke/)|8|41|246|8|48|63|0|缺|
|4|英语|下册|[english-g4down-54-luke](https://d3nmsqi4n72idj.cloudfront.net/book/english-g4down-54-luke/)|7|36|216|7|42|73|0|缺|
|5|数学|上册|[g5up-54-qingdao](https://d3nmsqi4n72idj.cloudfront.net/book/g5up-54-qingdao/)|13|106|636|13|78|0|0|缺|
|5|数学|下册|[g5down-54-qingdao](https://d3nmsqi4n72idj.cloudfront.net/book/g5down-54-qingdao/)|11|107|642|11|66|0|0|缺|
|5|科学|上册|[science-g5up-54-qingdao](https://d3nmsqi4n72idj.cloudfront.net/book/science-g5up-54-qingdao/)|8|37|222|8|48|0|0|缺|
|5|科学|下册|[science-g5down-54-qingdao](https://d3nmsqi4n72idj.cloudfront.net/book/science-g5down-54-qingdao/)|8|37|222|8|48|0|0|缺|
|5|英语|上册|[english-g5up-54-luke](https://d3nmsqi4n72idj.cloudfront.net/book/english-g5up-54-luke/)|8|42|252|8|48|56|0|缺|
|5|英语|下册|[english-g5down-54-luke](https://d3nmsqi4n72idj.cloudfront.net/book/english-g5down-54-luke/)|7|37|222|7|42|62|0|缺|

## 旧版兼容

|年级|科目|册次|官网教材 ID|目录项|常规课|常规题|挑战|挑战题|听读|故事|本地同 ID|
|---|---|---|---|---:|---:|---:|---:|---:|---:|---:|---|
|1|数学|上册|[g1up](https://d3nmsqi4n72idj.cloudfront.net/book/g1up/)|9|35|261|9|135|0|0|有|
|1|数学|下册|[g1down](https://d3nmsqi4n72idj.cloudfront.net/book/g1down/)|8|24|193|8|120|0|0|有|
|2|数学|上册|[g2up](https://d3nmsqi4n72idj.cloudfront.net/book/g2up/)|9|31|230|9|135|0|0|有|
|2|数学|下册|[g2down](https://d3nmsqi4n72idj.cloudfront.net/book/g2down/)|10|37|272|10|150|0|0|有|
|2|语文|上册|[chinese-g2up](https://d3nmsqi4n72idj.cloudfront.net/book/chinese-g2up/)|8|57|374|8|120|43|16|有|
|3|数学|上册|[g3up](https://d3nmsqi4n72idj.cloudfront.net/book/g3up/)|10|32|246|10|150|0|0|有|
|3|数学|下册|[g3down](https://d3nmsqi4n72idj.cloudfront.net/book/g3down/)|9|32|243|9|135|0|0|有|
|3|科学|上册|[science-g3up](https://d3nmsqi4n72idj.cloudfront.net/book/science-g3up/)|3|38|229|3|45|0|0|有|
|3|英语|上册|[english-g3up](https://d3nmsqi4n72idj.cloudfront.net/book/english-g3up/)|6|55|356|6|90|23|12|有|
|3|语文|上册|[chinese-g3up](https://d3nmsqi4n72idj.cloudfront.net/book/chinese-g3up/)|8|92|569|8|120|40|16|有|
|4|数学|上册|[g4up](https://d3nmsqi4n72idj.cloudfront.net/book/g4up/)|9|30|232|9|135|0|0|有|
|5|数学|上册|[g5up](https://d3nmsqi4n72idj.cloudfront.net/book/g5up/)|8|31|215|8|120|0|0|有|
|5|语文|上册|[chinese-g5up](https://d3nmsqi4n72idj.cloudfront.net/book/chinese-g5up/)|8|51|329|8|120|45|16|有|
|6|数学|上册|[g6up](https://d3nmsqi4n72idj.cloudfront.net/book/g6up/)|9|29|229|9|135|0|0|有|

## 缺独立选项音频的题目

题号取 JSON 中的 id。空白音频可能源于符号未配置读法。

|课程或挑战|题号|选项|
|---|---|---|
|chinese-g1down-u3-exam|14|1「。」 2「？」 3「！」|
|chinese-g1down-u8-kp8|13|1「！」 2「。」 3「，」 4「？」|
|chinese-g1down-u8-kp8|50|1「？」 2「。」 3「！」 4「，」|
|chinese-g1down-u8-kp8|51|1「，」 2「？」 3「！」 4「。」|
|chinese-g1up-u8-exam|10|1「。」 2「！」 3「？」 4「，」|
|chinese-g2down-u4-kp6|37|1「？」 2「。」 3「！」 4「：」|
|chinese-g2down-u4-kp6|38|1「。」 2「？」 3「！」 4「：」|
|chinese-g2down-u5-kp13|10|1「！ ？」 2「， ！」 3「， ？」 4「。 ？」|
|chinese-g2down-u6-exam|9|1「！」 2「。」 3「？」 4「，」|
|chinese-g2down-u7-kp9|14|1「？」 2「。」 3「！」 4「；」|
|chinese-g2down-u7-kp9|55|1「。」 2「！」 3「？」 4「，」|
|chinese-g2down-u7-kp9|56|1「！」 2「，」 3「。」 4「？」|
|chinese-g2down-u7-kp9|57|1「？」 2「。」 3「；」 4「！」|
|chinese-g2down-u7-kp9|59|1「。」 2「！」 3「？」 4「，」|
|chinese-g2up-u4-exam|20|5「U+E816」|
|chinese-g2up-u7-kp4|8|1「！」 2「。」 3「？」 4「，」|
|chinese-g2up-u7-kp4|28|1「。」 2「！」 3「？」 4「，」|
|chinese-g2up-u7-kp4|29|1「？」 2「，」 3「。」 4「！」|
|chinese-g2up-u7-kp4|32|1「。」 2「，」 3「？」 4「！」|
|chinese-g2up-u8-kp14|11|1「？」 2「。」 3「！」 4「：」|
|chinese-g2up-u8-kp14|92|1「。」 2「！」 3「？」 4「，」|
|chinese-g2up-u8-kp14|93|1「，」 2「。」 3「？」 4「！」|
|chinese-g2up-u8-kp14|96|1「。」 2「？」 3「，」 4「！」|
|chinese-g3down-u3-kp5|30|1「。」 2「、」 3「，」 4「：」|
|chinese-g3down-u3-kp5|33|1「，」 2「；」 3「、」 4「：」|
|chinese-g3down-u5-kp9|12|1「。」 2「！」 3「？」|
|chinese-g3down-u5-kp9|56|1「？」 2「，」 3「！」 4「。」|
|chinese-g3down-u5-kp9|57|1「。」 2「？」 3「，」 4「！」|
|chinese-g3down-u8-exam|12|1「！」 2「？」 3「。」 4「；」|
|chinese-g3up-u5-kp12|11|1「？」 2「。」 3「！」 4「，」|
|chinese-g3up-u5-kp12|79|1「，」 2「。」 3「？」 4「！」|
|chinese-g3up-u5-kp12|80|1「？」 2「，」 3「。」 4「！」|
|chinese-g3up-u5-kp12|83|1「。」 2「？」 3「，」 4「！」|
|chinese-g3up-u6-exam|7|1「， ？」 2「。 。」 3「， 。」 4「！ ！」|
|chinese-g4down-u5-kp10|7|1「。」 2「！」 3「？」 4「——」|
|chinese-g4down-u5-kp10|72|1「。」 2「，」 3「？」 4「！」|
|chinese-g4down-u5-kp10|73|1「，」 2「、」 3「。」 4「：」|
|chinese-g4down-u5-kp10|74|1「，」 2「。」 3「：」 4「？」|
|chinese-g4down-u5-kp10|75|1「。」 2「？」 3「，」 4「！」|
|chinese-g4down-u5-kp10|76|1「。？」 2「？？」 3「，。」 4「？！」|
|chinese-g4down-u7-kp13|90|1「√」 2「×」|
|chinese-g4down-u8-kp12|12|1「：」 2「，」 3「。」 4「；」|
|chinese-g4up-u2-kp6|15|1「， 。」 2「。 。」 3「！ ！」 4「， ？」|
|chinese-g5down-u8-kp7|15|1「。」 2「！」 3「？」|
|chinese-g5down-u8-kp7|48|1「。」 2「？」 3「！」 4「，」|
|chinese-g5up-u8-kp5|15|1「“ ”」 2「《 》」 3「‘ ’」 4「（ ）」|
|chinese-g6down-u2-kp7|13|1「？ ， ？」 2「？ 。 ？」 3「， ， 。」 4「。 ， 。」|
|chinese-g6up-u2-exam|13|1「。 ， ！」 2「、 、 ，」 3「， ， ！」 4「： ： 。」|
|english-g3down-u2-exam|22|5「?」|
|english-g3down-u3-kp2|13|3「/」|
|english-g3down-u4-exam|22|6「.」|
|english-g3down-u4-kp24|22|5「?」|
|english-g3down-u4-kp24|145|2「?」|
|english-g3down-u4-kp25|23|6「?」|
|english-g3down-u4-kp25|150|6「?」|
|english-g3down-u5-kp1|6|4「/」|
|english-g3up-u1-exam|11|4「/」|
|english-g3up-u2-exam|11|3「/」|
|english-g3up-u5-kp2|14|3「/」|
|english-g3up-u6-kp17|14|3「/」|
|english-g3up-u6-kp17|107|4「/」|
|english-g3up-u6-kp17|109|4「/」|
|english-g4down-u2-exam|22|6「.」|
|english-g4down-u2-kp1|22|5「?」|
|english-g4down-u4-kp18|22|4「?」|
|english-g4down-u4-kp18|106|5「?」|
|english-g4down-u4-kp19|23|4「.」|
|english-g4down-u4-kp19|111|4「.」|
|english-g4up-u5-exam|7|4「/」|
|english-g4up-u6-exam|22|5「.」|
|english-g4up-u6-kp22|22|4「.」|
|english-g4up-u6-kp22|23|6「?」|
|english-g4up-u6-kp22|129|3「.」|
|english-g4up-u6-kp22|130|2「?」|
|english-g4up-u6-kp22|131|3「.」|
|english-g4up-u6-kp22|132|4「?」|
|english-g5down-u1-exam|22|6「.」|
|english-g5down-u1-kp5|23|6「.」|
|english-g5down-u1-kp6|22|6「?」|
|english-g5down-u2-exam|22|5「.」|
|english-g5down-u2-kp2|22|7「？」|
|english-g5down-u2-kp3|23|6「.」|
|english-g5down-u3-exam|22|5「?」|
|english-g5down-u3-kp5|22|5「?」|
|english-g5down-u3-kp5|23|5「.」|
|english-g5down-u4-kp25|22|6「?」|
|english-g5down-u4-kp26|23|6「.」|
|english-g5down-u5-exam|22|5「.」|
|english-g5down-u5-kp2|22|4「?」|
|english-g5up-u1-exam|22|5「?」|
|english-g5up-u1-kp3|23|4「?」|
|english-g5up-u2-exam|22|5「?」|
|english-g5up-u2-kp3|23|5「.」|
|english-g5up-u4-exam|11|4「/; /」|
|english-g5up-u4-kp2|22|4「.」|
|english-g5up-u4-kp2|23|5「?」|
|english-g5up-u4-kp3|7|4「/」|
|english-g5up-u4-kp3|12|4「/; /」|
|english-g5up-u6-exam|22|5「?」|
|english-g5up-u6-kp2|22|5「?」|
|english-g5up-u6-kp2|23|5「?」|
|english-g6down-u1-kp22|23|5「?」|
|english-g6down-u3-exam|22|5「.」|
|english-g6down-u3-kp22|22|5「.」|
|english-g6down-u3-kp23|23|6「?」|
|english-g6up-u1-exam|14|4「/」|
|english-g6up-u3-kp23|22|5「?」|
|english-g6up-u3-kp23|135|6「?」|
|english-g6up-u3-kp23|136|5「?」|
|english-g6up-u3-kp23|137|5「?」|
|english-g6up-u3-kp23|138|6「?」|
|english-g6up-u3-kp23|139|5「?」|
|english-g6up-u3-kp24|23|6「.」|
|english-g6up-u5-kp25|22|5「?」|
|english-g6up-u6-kp21|22|5「?」|
|g1down-u6-kp1|14|4「-」|
|g2down-u6-exam|8|1「△」 2「□」 3「○」|
|g4up-u1-exam|16|3「==」|
|g6up-u6-kp1|14|3「==」|
|science-g3down-u3-kp11|77|1「√」 2「×」|
|science-g4up-u1-kp17|107|1「√」 2「×」|
|science-g4up-u3-kp12|89|4「D. ℃」|
|science-g4up-u3-kp26|157|1「√」 2「×」|
|science-g4up-u3-kp4|44|1「√」 2「×」|
|science-g5down-u1-kp15|103|1「√」 2「×」|
