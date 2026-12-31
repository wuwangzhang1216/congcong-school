/* Original illustrated chapter headers. Run with Node from the repository root. */
const sharp=require('sharp'), fs=require('node:fs'), path=require('node:path');
const out=path.resolve(process.argv[2]||'dist/issue78-fix/art/story-images');
const red='#ff574f',ink='#254963',blue='#1488dc',mint='#28bb93',sun='#ffbd24',cream='#fffbee',white='#ffffff',orange='#f97d31',brown='#aa5d3e',leaf='#76cd3a',violet='#9160df',pink='#ff7fa9';
const g=(x,y,s,r,body)=>'<g transform="translate('+x+' '+y+') rotate('+r+') scale('+s+')">'+body+'</g>';
const box=(x,y,w,h,r,c)=>'<rect x="'+x+'" y="'+y+'" width="'+w+'" height="'+h+'" rx="'+r+'" fill="'+c+'"/>';
const oval=(x,y,a,b,c)=>'<ellipse cx="'+x+'" cy="'+y+'" rx="'+a+'" ry="'+b+'" fill="'+c+'"/>';
const dot=(x,y,r,c)=>oval(x,y,r,r,c);
const P=(d,c,stroke='none',w=0)=>'<path d="'+d+'" fill="'+c+'" stroke="'+stroke+'" stroke-linejoin="round" stroke-linecap="round" stroke-width="'+w+'"/>';
const L=(d,c,w)=>P(d,'none',c,w);
const seq=(n,fn)=>Array.from({length:n},(_,i)=>fn(i)).join('');
const smile=()=>dot(-15,0,5,ink)+dot(15,0,5,ink)+oval(-22,9,6,3,'#ff9e88')+oval(22,9,6,3,'#ff9e88')+L('M-6 7 Q0 15 6 7',ink,3);
const star=(c=sun)=>P('M0 -54 L16 -20 54 -14 27 12 34 50 0 32 -34 50 -27 12 -54 -14 -16 -20Z',c,c,9);
const tree=(c)=>box(-6,-37,12,46,5,brown)+dot(0,-65,36,c)+dot(23,-41,25,c)+dot(-24,-40,26,c)+L('M0 -9 V-56 M0 -28 L-18 -44 M0 -35 L13 -51','#177d6d',5);
const plant=(c)=>P('M0 3Q-8 -46 -46 -34 Q-42 1 0 3 M0 3 Q0 -36 33 -39 Q43 -8 0 3',c)+P('M0 4 Q-32 -33 -6 -61 Q22 -40 0 4','#9bea64');
const apple=()=>L('M0 -25 Q0 -41 11 -55',brown,9)+P('M0 -41 Q-31 -31 -36 -57 Q-6 -65 0 -41',mint)+P('M0 -29C-61 -56 -62 27 -27 45Q-15 52 0 44 Q23 55 35 36 C61 -1 46 -49 0 -29',red)+L('M-32 4 Q-33 -10 -23 -13','#ffa293',8);
const leafPic=P('M-36 42 Q-67 -35 44 -54 Q65 52 -36 42',leaf)+L('M-51 54 L25 -27 M-6 5V-20 M-22 25L14 22','#16886d',6);
const face=dot(0,2,46,'#ffdfac')+P('M-48 6 Q-58 -53 2 -51Q58 -52 46 4Q23 -8 16 -29Q-29 1 -48 6',brown)+g(0,10,1,0,smile());
const book=(c)=>box(-50,-50,100,106,10,c)+box(-44,26,96,23,7,cream)+box(-50,-56,100,92,10,c)+box(-38,-56,6,92,3,'#00000024')+g(7,-12,.44,0,star(cream))+P('M18 37h12v25l-6 -5 -6 5Z',red);
const tag=(c)=>P('M-53 -23L-20 -54 H49V32H-19L-53 0Z',c,c,8)+dot(-33,-11,6,white)+L('M-7 -23H31 M-7 -5H16',cream,7);
const ticket=box(-43,-58,86,109,8,cream)+P('M-43 47l11 11 11 -11 11 11 11 -11 11 11 11 -11 11 11 9 -11',cream)+seq(4,i=>box(-28,-37+i*19,i===1?32:56,7,3,i===3?red:'#84b1d1'));
const flag=L('M-30 54V-52',ink,8)+P('M-30 -51Q-8 -62 11 -49Q26 -40 48 -51V1Q27 13 8 1Q-13 -13 -30 1Z',red)+dot(-30,-55,7,sun);
const ruler=box(-21,-61,42,122,6,sun)+seq(10,i=>box(-21,-49+i*11,i%3?10:20,3,1,brown))+dot(9,49,5,cream);
const wheel=(x)=>dot(x,36,16,ink)+dot(x,36,7,white);
const stamp=box(-58,-39,116,83,12,cream)+P('M-54 -35L0 9 54 -35','#bfdefa')+P('M-54 -38L0 4 54 -38',white)+g(0,4,.29,0,star(red));
const kite=P('M0 -60L48 -13 0 50 -48 -13Z',sun)+P('M0 -60L48 -13H0V50L-48 -13H0Z',red)+L('M0 -60V50 M-47 -13H47',white,3)+L('M0 50Q14 66 32 49',ink,3)+P('M23 49l-11 -10 4 21 13 -21 5 16',blue);
const pencil=box(-14,-47,28,78,4,sun)+box(-14,-39,8,71,1,orange)+box(-14,-61,28,17,6,pink)+box(-14,-48,28,8,2,'#bde6f3')+P('M-14 29H14L0 62Z','#ffddb1')+P('M-7 48H7L0 62Z',ink);
const calendar=box(-53,-47,106,100,12,white)+box(-53,-47,106,27,9,red)+box(-53,-34,106,14,1,red)+seq(2,i=>box(-32+i*54,-57,11,23,5,ink))+seq(12,i=>box(-39+i%4*22,-10+Math.floor(i/4)*19,13,12,3,i===6?red:'#93d4f3'));
const hat=P('M-45 1Q-43 -47 0 -45Q44 -47 44 4Z',blue)+P('M-48 0Q15 -3 56 13L43 23H-46Z','#1259ad')+g(5,-20,.23,0,star());
const jar=(c)=>box(-38,-40,76,90,16,c)+box(-43,-48,86,16,6,cream)+box(-36,-57,72,12,4,c)+box(-38,-17,76,43,2,cream)+g(0,1,.76,0,smile());
const clock=dot(0,0,55,blue)+dot(0,0,45,cream)+seq(12,i=>g(0,0,1,30*i,box(-2,-41,4,8,2,'#6dbed8')))+L('M0 -29V0L22 9',ink,7)+dot(0,0,6,red);
const cup=box(-49,-22,98,70,18,orange)+seq(5,i=>box(-40+i*18,-16,9,57,4,sun))+L('M-37 -15 Q0 -92 37 -15',brown,9)+box(-56,-28,112,15,6,'#f59521');
const bird=dot(0,0,44,blue)+P('M-18 36Q-42 41 -65 3Q-32 -5 -18 15','#2dcfff')+oval(-4,16,22,17,'#9ee3fa')+P('M36 -10L62 1 36 8Z',sun)+dot(20,-14,6,ink);
const symbol={
 star:star()+g(0,0,.76,0,smile()), tree:g(0,51,1.04,0,tree(mint)), apple:apple(), leaf:leafPic, book:book(blue), diary:book(violet), note:stamp, card:ticket, ruler, clock, kite, calendar, pencil, bag:L('M-16 -34V-42Q-16 -62 0 -62Q16 -62 16 -42V-34',brown,8)+box(-56,0,112,45,9,'#db3449')+box(-46,-46,92,105,20,red)+box(-37,5,74,42,11,'#e53152')+box(-36,6,72,7,4,sun)+box(12,10,7,18,3,sun)+g(0,-21,.65,0,smile()),
 flag, bell:P('M-42 26H42Q32 13 32 -10A32 32 0 0 0 -32 -10Q-32 12 -42 26',sun)+dot(0,33,13,orange)+box(-50,20,100,14,7,sun)+L('M-16 -11Q-17 -22 -7 -25',white,6),
 cap:hat, face, crown:P('M-51 -31L-23 -6 0 -46 23 -6 51 -31 40 39H-40Z',sun,sun,7)+box(-45,26,90,16,5,orange)+dot(0,9,10,red)+dot(-52,-30,8,sun)+dot(52,-30,8,sun)+dot(0,-47,8,sun),
 tag:tag(red), ticket:tag(mint), can:jar(mint), milk:jar('#5ccae9'), basket:cup, fruit:g(16,-13,.72,10,apple())+g(-16,-14,.66,-13,apple())+g(0,18,.78,0,cup),
 photo:box(-53,-50,106,106,7,white)+box(-45,-43,90,80,5,'#a5dff8')+g(0,-1,.75,0,face),
 flower:g(0,38,.75,0,plant(mint))+seq(6,i=>g(0,-15,1,i*60,oval(0,-25,17,21,pink)))+dot(0,-15,18,sun),
 bird, fish:P('M-13 0L-60 -34V34Z',orange)+oval(6,0,46,34,sun)+P('M-5 -32Q-23 0 -5 32H12Q-5 0 12 -32',white)+dot(31,-7,5,ink)+L('M39 10L45 9',brown,3),
 dog:oval(0,6,46,44,'#ffce66')+oval(-43,-20,17,34,brown)+oval(43,-20,17,34,brown)+oval(0,24,25,23,cream)+dot(-18,-1,5,ink)+dot(18,-1,5,ink)+oval(0,15,9,7,ink)+oval(0,32,7,9,pink),
 truck:box(-61,-41,83,73,11,blue)+P('M20 -19H42L59 1V33H19Z','#51c7ee')+box(26,-10,18,21,3,white)+box(-62,22,124,14,5,'#26589a')+g(-20,-11,.42,0,book(sun))+wheel(-34)+wheel(34),
 plane:P('M-59 -16L58 -51 8 49 -11 4Z',white)+P('M-11 4L58 -51 -16 31Z','#6bbcee'),
 boat:P('M-61 14H61L33 43H-34Z',blue)+P('M-3 8V-57L-44 8Z',white)+P('M3 8V-35L42 8Z',red),
 pot:g(0,0,1,0,plant(mint))+P('M-45 0H45L34 50H-34Z',blue)+box(-52,-6,104,17,4,'#24c4f7')+g(0,24,.75,0,smile()),
 sun:seq(10,i=>g(0,0,1,i*36,box(-4,-61,8,15,4,sun)))+dot(0,0,39,sun)+smile(),
 gift:box(-46,-17,92,69,7,red)+L('M0 -24Q-45 -25 -29 -47Q-14 -60 0 -24Q39 -33 26 -49Q10 -61 0 -24',sun,11)+box(-53,-27,106,22,5,pink)+box(-8,-28,16,80,2,sun),
 shirt:P('M-26 -42L-58 -15 -40 9 -29 1 -29 48H29V1L40 9 58 -15 26 -42H14Q0 -19 -14 -42Z',sun,sun,5)+g(0,6,.34,0,star(white)),
 sign:box(-9,-53,18,113,6,brown)+P('M-53 -39H27L59 -9 27 20H-53Z',orange,orange,5)+L('M-30 -9H28 M11 -25L28 -9 11 6',cream,9),
 box:box(-43,-24,86,72,5,orange)+P('M-43 -21L-60 -48H-17L0 -21 17 -48H60L43 -21Z',sun)+box(-9,-24,18,39,2,cream),
 mic:L('M0 19V52 M-21 51H21M-36 -11V-2A36 36 0 0 0 36 -2V-11',ink,9)+box(-24,-58,48,78,24,blue)+seq(3,i=>box(-16,-43+i*14,32,6,3,white)),
 door:box(-44,-55,88,110,4,white)+box(-36,-45,72,100,4,blue)+box(-28,-36,56,34,4,'#91dff3')+dot(22,18,6,sun),
 drums:box(-49,-28,98,67,8,red)+L('M-45 -22L-23 25 0 -22 23 25 44 -22',cream,6)+box(-51,28,102,15,6,sun)+oval(0,-28,51,16,sun)+oval(0,-31,45,11,cream),
 shell:P('M-19 40Q-90 -28 -34 -31Q-21 -58 0 -40Q21 -58 34 -31Q90 -28 19 40Z',pink)+L('M-23 -26L-9 25 M0 -28V25M23 -26L9 25',cream,6)+box(-22,34,44,11,5,red),
 medallion:P('M-43 -54H-13L15 0H-18Z',blue)+P('M43 -54H13L-15 0H18Z','#51cdf6')+dot(0,17,38,orange)+dot(0,14,34,sun)+g(0,14,.4,0,star(cream)),
 coin:dot(0,0,52,orange)+dot(0,-3,48,sun)+dot(0,-3,38,orange)+g(0,-4,.5,0,star(cream)),
 paw:oval(0,18,35,27,brown)+seq(4,i=>g(0,13,1,i*39-58,oval(0,-47,12,17,brown))),
 bee:oval(-12,-32,15,25,white)+oval(14,-31,15,27,white)+oval(0,4,50,33,sun)+box(-25,-24,10,56,5,brown)+box(-4,-29,10,65,4,brown)+dot(32,-2,5,ink)+dot(29,12,6,pink),
 board:box(-59,-43,118,86,7,brown)+box(-51,-35,102,70,3,'#1a776a')+L('M-29 -2H-7 M-18 -13V10 M8 -2H29',white,6)+box(12,31,22,6,2,white),
};
const sets={
 'g3up-beishida-2026':[
 'milk card|crown card|pencil card|leaf boat','ruler pencil|pencil ruler|leaf sign|card ruler','sign flag|card tree|flower clock|tree book',
 'book diary|tag sign|board apple|ruler face|truck book','sign leaf|door star|fruit box|box star','gift card|bird flower|door leaf|sign ruler|fish pencil',
 'shirt face|photo shirt|shirt gift|diary ticket','clock star|can pot|basket flag|tree sign','tag bag|ruler sign|diary coin|medallion pot|pencil tag|dog ruler',
 'boat ticket|bee leaf|fruit tag|apple card','calendar flower|calendar clock|clock note|calendar book'],
 'english-g3up-hujiao-2026':[
 'bag book|flag medallion|star door|card pencil','photo book|shell gift|cap photo|mic note','face cap|leaf face|photo pencil|face card',
 'kite bell|kite sign|bag kite|kite note','apple note|gift milk|apple sign|face apple','medallion flag|drums paw|box mic|pot leaf',
 'note shell|sun flag|mic kite|card sun','gift face|note gift|card flag|tree gift']
};
const blues=[['#b8ebfd','#70d9b6','#24b5a7'],['#ffe8ad','#ffc681','#fa9771'],['#dedaff','#b9a9fa','#8478dc'],['#caf3fa','#7ac7ff','#3895de'],['#ffe0db','#ffabc1','#f07695'],['#d7f7c0','#a2de67','#54bc79']];
function scene(index,a,b){
 const [sky,hill,land]=blues[(index*5+Math.floor(index/5))%blues.length];
 const cloud=dot(-42,0,24,white)+dot(0,-14,38,white)+dot(38,0,24,white)+box(-42,-5,80,29,5,white);
 const delta=(index*37)%51;
 let bg=box(0,0,800,370,0,sky)+dot(index%2?615:184,88,41,'#fff6c2')+
 g(96,100-delta,.86,0,cloud)+g(686,79+delta,.72,0,cloud)+
 oval(120,389,396,174+delta,hill)+oval(740,402,430,186-delta,hill)+
 oval(383,450,640,172,land);
 for(let i=0;i<6;i++){
   const x=[19,96,169,645,734,806][i],s=.7+((i*11+index)%8)/11;
   bg+=g(x,281+((index+i)%4)*11,s,0,tree(i%2?land:hill));
 }
 const sx=index%3===1?1:-1;
 const obj=(k,x,y,z,r)=>oval(x,301,69*z,10*z,'#14397d23')+g(x,y,z,r,symbol[k]);
 const items=obj(b,400+sx*94,221,1.35,sx*14)+obj(a,400-sx*44,185,1.94,-sx*(index%4*4+3));
 const sparkle=P('M0 -18Q1 -1 15 0Q1 1 0 18Q-1 1 -15 0Q-1 -1 0 -18',white);
 return '<svg xmlns="http://www.w3.org/2000/svg" width="800" height="370">'+bg+items+g(236,100+delta,1,0,sparkle)+g(549,96-delta/2,.84,0,sparkle)+g(575,134,.5,0,sparkle)+g(119,372,1.9,5,plant('#198f83'))+g(712,377,2.1,-4,plant('#16977c'))+seq(8,i=>g(160+(i*71+delta)%490,319+i%3*17,.55,0,oval(0,0,13,5,'#ffffff70')))+ '</svg>'
}
(async()=>{
 let i=0;
 for(const [book,units] of Object.entries(sets)){
  const folder=path.join(out,book);fs.mkdirSync(folder,{recursive:true});
  for(const [ui,str] of units.entries()){
   let u=book.startsWith('english')?ui+1:[1,2,101,3,4,5,102,6,7,8,103][ui];
   for(const [si,pair] of str.split('|').entries()){
    const [a,b]=pair.split(' ');if(!symbol[a]||!symbol[b])throw Error(pair);
    await sharp(Buffer.from(scene(i++,a,b))).jpeg({quality:90,mozjpeg:true}).toFile(path.join(folder,book+'-r3-u'+u+'-'+(si+1)+'.jpg'));
   }
  }
 }
 if(i!==80) throw Error(i);console.log(i+' original story covers');
})()
