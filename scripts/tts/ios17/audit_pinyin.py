"""Map an isolated Pinyin reading to Mandarin homophones, keeping the original screen text."""

import re
from plan import normalize
from pinyin_speech import READINGS, TOKEN, first_tone

# Common CJK candidates grouped by their isolated ICU Han-Latin reading.
# Explicit corrections below avoid polyphonic defaults and distinguish malformed distractors.
ANCHORS = {
    pair[:-1]: pair[-1]
    for pair in """
biàn变 biǎn扁 bà爸 bàn半 bàng傍 bào报 bái白 báo薄 bèi被 bèn笨 bí鼻 bò孹
bó伯 bù不 bā巴 bāi掰 bān搬 bāng帮 bāo包 bēi杯 bēn奔 bēng绷 běi北 běng埄
bō波 bǎn板 bǎo保 bǐng饼 bǔ补 chuán船 chuí垂 chuāng窗 chà差 chàn颤 chán缠 cháng常
cháo朝 chè澈 chèn衬 chèng秤 chéng成 chí持 chòng揰 chóng虫 chóu愁 chù处 chú除 chā插
chāi拆 chān搀 chēng称 chěng骋 chōng冲 chǎn产 chǎng场 chǔ楚 cuì脆 cuǐ璀 cài菜 càn灿
cáng藏 cáo槽 cè侧 cì次 cí词 còng憁 cóng从 cān参 cī疵 cōng匆 cǎi彩 cǎo草
diàn店 diào调 dié蝶 duì对 duān端 duǒ朵 dà大 dài带 dàn但 dàng荡 dào到 dá达
dì第 dìng定 dòng动 dù度 dùn顿 dā搭 dān单 dēng灯 dīng丁 dūn蹲 dǎn胆 dǎo导
dǐng顶 dǒu抖 fà珐 fàn饭 fèn份 fèng缝 féng逢 fó仏 fù复 fā发 fāng方 fēi飞
fēn分 fēng风 fěng讽 fū夫 fǎ法 fǔ甫 guàn贯 guì柜 guó国 guǐ鬼 guǒ果 gài概
gàn干 gòng共 gòu构 gù故 gāi该 gān杆 gāng刚 gāo高 gē歌 gěi给 gōng公 gǎi改
gǎn感 gǎng港 gǎo稿 gǒu狗 gǔ古 huà话 huá滑 huán环 huì会 huó活 huā花 huī灰
huǒ火 hào号 hái还 háng航 háo豪 hè贺 hèng堼 hé和 héng横 hòu后 hóng红 hù护
hùn混 hú湖 hún浑 hē喝 hēi黑 hēng哼 hěn很 hōng轰 hū忽 hūn昏 hǎo好 hǒng唝
hǔ虎 jià架 jiàn见 jiàng降 jiào叫 jié结 jiā家 jiān间 jiāo交 jiǎ假 jiǎng讲 jiǎo角
jiǔ九 juàn倦 jué觉 jì记 jìn进 jìng境 jí急 jù句 jú局 jī机 jīn金 jīng经
jū居 jūn军 jǐ己 jǐn紧 jǐng景 jǔ举 kài勓 kàn看 káng扛 kè课 kòng控 kāi开
kān刊 kāng康 kě可 kěn肯 kōng空 kū枯 kǎi楷 kǎn砍 kǒu口 liàng亮 liáng凉 liè列
liú留 liǔ柳 luò落 luó罗 là蜡 lài赖 làn烂 lào酪 lái来 lán蓝 láng郎 láo劳
lè乐 lì例 lín林 líng铃 lòu漏 lù路 lūn抡 lǎo老 lǐ里 lǔ鲁 lǚ旅 lǜ绿
miàn面 mà骂 mài卖 mào冒 má麻 mái埋 mán瞒 máo毛 mèi妹 mèn闷 méi没 mén门
mì密 mí迷 mín民 míng明 mò末 mó模 mù木 mú墲 mā妈 māo猫 mēn椚 mēng擝
mō摸 mǎ马 mǎi买 mǐ米 mǒ抹 nián年 niú牛 niǎo鸟 niǔ纽 nuǎn暖 nàn婻 nào闹
nán难 nèn嫩 nì逆 nìng泞 níng宁 nǎ哪 nǎi奶 nǐ你 nǚ女 piàn片 pián楄 piān偏
piě丿 pà怕 pàng胖 pá爬 páng旁 pén盆 péng朋 pí皮 pín贫 píng平 pò破 pó婆
pù铺 pú葡 pā啪 pāi拍 pāng乓 pēi胚 pěng捧 pī批 pīng乒 pō坡 pū扑 pǎng嗙
pǔ普 qiào翘 qián前 qiáng墙 qiáo桥 qiè切 qiú求 qiān签 qiāo敲 qiě且 qiū秋 qiǎn浅
qiǎng抢 qiǎo巧 quán全 què确 quān圈 qì气 qí其 qín琴 qíng情 qù去 qún群 qī期
qīng清 qū区 qǐ起 qǐn寝 qǐng请 qǔ取 rán然 rè热 rèn认 rén人 rì日 ròu肉
róng容 rēng扔 rǎng嚷 rǒu楺 shuài蟀 shuì睡 shuò烁 shuāi摔 shuō说 shuǐ水 shàn扇 shàng上
shào绍 shèn甚 shèng盛 shé蛇 shéng绳 shì是 shí时 shù树 shú熟 shā沙 shāi筛 shān山
shāng伤 shāo梢 shēn身 shēng声 shěng省 shī诗 shū书 shǎn闪 shǐ使 shǒu手 shǔ属 suō缩
suǐ髓 sài赛 sàn散 sè色 sì四 sù速 sú俗 sā撒 sāi塞 sī思 sū苏 sǎn伞
sǒu擞 tián填 tiáo条 tiān天 tiāo挑 tuō托 tài态 tào套 tái台 tán谈 táo陶 tè特
téng藤 tíng停 tòng痛 tóng同 tóu头 tú图 tā它 tāng汤 tīng听 tūn吞 tǎn毯 tǔ土
wàng望 wán完 wèi为 wèn问 wèng瓮 wéi围 wù物 wān弯 wēi微 wēn温 wēng翁 wěi尾
wěn稳 wū屋 wǔ五 xiàn现 xiàng像 xiào笑 xiá霞 xiáng详 xiè谢 xié鞋 xióng雄 xiā虾
xiāng相 xiāo消 xiē些 xiě写 xiōng胸 xiǎn显 xiǎo小 xuàn炫 xuán旋 xué学 xuān喧 xuē削
xuě雪 xuǎn选 xì细 xìn信 xìng兴 xíng行 xù序 xī西 xīn心 xīng星 xū需 xǔ许
yuán原 yuè月 yà揠 yàn燕 yàng样 yào要 yá芽 yán颜 yáng阳 yè叶 yì意 yìng映
yí移 yín银 yíng迎 yòng用 yòu又 yù遇 yú于 yún云 yā压 yān烟 yī一 yīn音
yīng应 yǎ雅 yǎn眼 yǎng养 yǐ以 yǒng勇 yǒu有 yǔ语 zhuàn赚 zhuó啄 zhuī追 zhuō桌
zhuǎn转 zhàn站 zhào照 zhá铡 zhè这 zhèng正 zhé折 zhì置 zhí直 zhòng重 zhù住 zhú逐
zhā扎 zhān沾 zhāng张 zhāo招 zhē遮 zhēn真 zhēng筝 zhěng整 zhī知 zhōng中 zhū珠 zhǎ眨
zhǎn展 zhǎng长 zhǎo找 zhǐ只 zhǒng种 zuàn攥 zuì最 zuān钻 zàng脏 zào造 zá杂 zè仄
zé则 zéi贼 zì字 zòng粽 zú足 zā咂 zāi栽 zī资 zǎi宰 zǎo早 zǐ子 zǒu走
ài爱 áng昂 è饿 é鹅 ó哦 ā阿 āi挨 ān安 āo凹 ē妸 ēn恩 ě噁
ō喔 ǎi矮
""".split()
}
ANCHORS.update(
    {
        a: b
        for a, b in [
            w.split(":")
            for w in """
biǎn:匾 báo:雹 bò:薄荷的薄 bó:博 bù:步 běng:绷的第三声
chà:岔 cháo:潮 chòng:冲的第四声 chù:触 chēng:撑 chǎng:厂 còng:葱的第四声 cān:餐
diào:掉 fà:发的第四声 fèng:凤 fó:佛 gàn:干的第四声 gān:甘 hào:浩 hèng:横的第四声 héng:恒 hé:河
hùn:混的第四声 hē:喝 hǒng:哄 jiàng:酱 jiān:尖 jiǎ:甲 jiǎo:脚 jué:决 kài:慨 kǎi:凯
lè:乐 lì:力 lūn:抡的第一声 méi:梅 mó:摩 mú:模的第二声 mēng:蒙的第一声 mēn:闷的第一声 mèn:闷的第四声
nàn:难的第四声 nán:男 pián:便的第二声 piě:撇的第三声 pù:瀑 pǎng:庞的第三声 qiào:窍 qiè:怯 quān:圈
rǒu:柔的第三声 shuài:帅 shàn:善 shèng:胜 shǔ:鼠 sàn:散的第四声 sā:撒 sāi:腮 tiāo:挑的第一声
wèi:位 xiāng:香 xuē:靴 xìng:性 xíng:型 yà:亚 yī:衣 yīng:英 yán:言 yǔ:雨 zhòng:众
zhā:渣 zhōng:钟 zhǎng:掌 zhǐ:纸 zhǒng:肿 zàng:葬 zǐ:紫 ē:婀 ě:恶心的恶 āi:哀
báicài:白菜 chénɡ:成 chǔlǐ:楚里 cuí:崔 cǒng:葱的第三声 dàochù:到处 huìr:会儿 hǔn:昏的第三声 jìnchù:近处
jín:金的第二声 jü:鸡，迂 kěng:坑的第三声 lü:勒，迂 mófǎng:模仿 móxíng:模型 múyàng:模样 mǎimài:买卖 niù:拗的第四声
nü:讷，迂 nǎinai:奶奶 píqiú:皮球 pǎ:帕的第三声 pǐng:平的第三声 qü:七，迂 qǔn:群的第三声 shóu:熟的第二声
xü:西，迂 yué:约的第二声 yùe:衣，物，婀 yüè:衣，迂，饿 yǜ:衣，玉 zháo:着的第二声
zhòngdàn:众但 zhòngjiǎng:中奖 zhùchù:住处 zhōngguó:中国 zhōngjiān:中间 à:啊的第四声 á:啊的第二声
ì:意 í:姨 ò:哦的第四声 ù:物 ú:无 ún:云 ü:迂 üe:约 üx:迂，西 ī:衣 ū:乌 ūn:温 ǎ:啊的第三声
ǐ:椅 ǒ:哦的第三声 ǔ:五 ǘ:鱼 ǚ:雨
mēi:妹的第一声 nǖ:女的第一声 lǖ:旅的第一声 nū:奴的第一声 ēi:诶的第一声 ēng:后鼻韵母，鞥
iao:腰 iong:雍 ja:鸡，阿
""".split()
        ]
    }
)


def pronounce(s):
    def anchor(m):
        raw = m.group()
        token = raw.replace("ɡ", "g").replace("ɑ", "a")
        if token != token.lower():
            return raw
        if token in ANCHORS:
            return ANCHORS[token]
        if token in READINGS:
            return ANCHORS.get(READINGS[token], READINGS[token])
        if re.fullmatch("[a-z]+", token):
            return ANCHORS.get(first_tone(token), raw)
        return raw

    return TOKEN.sub(anchor, normalize(s)).replace(" / ", "，斜线，")


ANCHORS.update(
    {
        "mī": "咪",
        "mū": "木的第一声",
        "hāng": "夯",
        "gū": "姑",
        "fà": "珐",
        "gàn": "干",
        "bò": "薄荷的薄",
        "lūn": "抡",
        "mú": "模样的模",
        "nàn": "难民的难",
        "zháo": "着火的着",
    }
)
