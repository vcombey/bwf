# Character data from Unicode 16.0.0 for PostgreSQL names. See UNICODE-LICENSE.
import Base
import ../../libs/http/Text.bend as Text
import ../Tooling/Syntax.bend as Lex

type UpperRange is Data:
  UpperRange{first: U32, last: U32, step: U32, offset: U32}

type Expansion is Data:
  Expansion{code: U32, uppercase: String}

type WordRange is Data:
  WordRange{first: U32, last: U32}

def upper_ranges0() -> List<&2, UpperRange>:
  [UpperRange{181,181,1,743}, UpperRange{224,246,1,4294967264}, UpperRange{248,254,1,4294967264}, UpperRange{255,255,1,121},
   UpperRange{257,303,2,4294967295}, UpperRange{305,305,1,4294967064}, UpperRange{307,311,2,4294967295}, UpperRange{314,328,2,4294967295},
   UpperRange{331,375,2,4294967295}, UpperRange{378,382,2,4294967295}, UpperRange{383,383,1,4294966996}, UpperRange{384,384,1,195},
   UpperRange{387,389,2,4294967295}, UpperRange{392,392,1,4294967295}, UpperRange{396,396,1,4294967295}, UpperRange{402,402,1,4294967295},
   UpperRange{405,405,1,97}, UpperRange{409,409,1,4294967295}, UpperRange{410,410,1,163}, UpperRange{411,411,1,42561},
   UpperRange{414,414,1,130}, UpperRange{417,421,2,4294967295}, UpperRange{424,424,1,4294967295}, UpperRange{429,429,1,4294967295}]

def upper_ranges1() -> List<&2, UpperRange>:
  [UpperRange{432,432,1,4294967295}, UpperRange{436,438,2,4294967295}, UpperRange{441,441,1,4294967295}, UpperRange{445,445,1,4294967295},
   UpperRange{447,447,1,56}, UpperRange{453,453,1,4294967295}, UpperRange{454,454,1,4294967294}, UpperRange{456,456,1,4294967295},
   UpperRange{457,457,1,4294967294}, UpperRange{459,459,1,4294967295}, UpperRange{460,460,1,4294967294}, UpperRange{462,476,2,4294967295},
   UpperRange{477,477,1,4294967217}, UpperRange{479,495,2,4294967295}, UpperRange{498,498,1,4294967295}, UpperRange{499,499,1,4294967294},
   UpperRange{501,501,1,4294967295}, UpperRange{505,543,2,4294967295}, UpperRange{547,563,2,4294967295}, UpperRange{572,572,1,4294967295},
   UpperRange{575,576,1,10815}, UpperRange{578,578,1,4294967295}, UpperRange{583,591,2,4294967295}, UpperRange{592,592,1,10783}]

def upper_ranges2() -> List<&2, UpperRange>:
  [UpperRange{593,593,1,10780}, UpperRange{594,594,1,10782}, UpperRange{595,595,1,4294967086}, UpperRange{596,596,1,4294967090},
   UpperRange{598,599,1,4294967091}, UpperRange{601,601,1,4294967094}, UpperRange{603,603,1,4294967093}, UpperRange{604,604,1,42319},
   UpperRange{608,608,1,4294967091}, UpperRange{609,609,1,42315}, UpperRange{611,611,1,4294967089}, UpperRange{612,612,1,42343},
   UpperRange{613,613,1,42280}, UpperRange{614,614,1,42308}, UpperRange{616,616,1,4294967087}, UpperRange{617,617,1,4294967085},
   UpperRange{618,618,1,42308}, UpperRange{619,619,1,10743}, UpperRange{620,620,1,42305}, UpperRange{623,623,1,4294967085},
   UpperRange{625,625,1,10749}, UpperRange{626,626,1,4294967083}, UpperRange{629,629,1,4294967082}, UpperRange{637,637,1,10727}]

def upper_ranges3() -> List<&2, UpperRange>:
  [UpperRange{640,640,1,4294967078}, UpperRange{642,642,1,42307}, UpperRange{643,643,1,4294967078}, UpperRange{647,647,1,42282},
   UpperRange{648,648,1,4294967078}, UpperRange{649,649,1,4294967227}, UpperRange{650,651,1,4294967079}, UpperRange{652,652,1,4294967225},
   UpperRange{658,658,1,4294967077}, UpperRange{669,669,1,42261}, UpperRange{670,670,1,42258}, UpperRange{837,837,1,84},
   UpperRange{881,883,2,4294967295}, UpperRange{887,887,1,4294967295}, UpperRange{891,893,1,130}, UpperRange{940,940,1,4294967258},
   UpperRange{941,943,1,4294967259}, UpperRange{945,961,1,4294967264}, UpperRange{962,962,1,4294967265}, UpperRange{963,971,1,4294967264},
   UpperRange{972,972,1,4294967232}, UpperRange{973,974,1,4294967233}, UpperRange{976,976,1,4294967234}, UpperRange{977,977,1,4294967239}]

def upper_ranges4() -> List<&2, UpperRange>:
  [UpperRange{981,981,1,4294967249}, UpperRange{982,982,1,4294967242}, UpperRange{983,983,1,4294967288}, UpperRange{985,1007,2,4294967295},
   UpperRange{1008,1008,1,4294967210}, UpperRange{1009,1009,1,4294967216}, UpperRange{1010,1010,1,7}, UpperRange{1011,1011,1,4294967180},
   UpperRange{1013,1013,1,4294967200}, UpperRange{1016,1016,1,4294967295}, UpperRange{1019,1019,1,4294967295}, UpperRange{1072,1103,1,4294967264},
   UpperRange{1104,1119,1,4294967216}, UpperRange{1121,1153,2,4294967295}, UpperRange{1163,1215,2,4294967295}, UpperRange{1218,1230,2,4294967295},
   UpperRange{1231,1231,1,4294967281}, UpperRange{1233,1327,2,4294967295}, UpperRange{1377,1414,1,4294967248}, UpperRange{4304,4346,1,3008},
   UpperRange{4349,4351,1,3008}, UpperRange{5112,5117,1,4294967288}, UpperRange{7296,7296,1,4294961042}, UpperRange{7297,7297,1,4294961043}]

def upper_ranges5() -> List<&2, UpperRange>:
  [UpperRange{7298,7298,1,4294961052}, UpperRange{7299,7300,1,4294961054}, UpperRange{7301,7301,1,4294961053}, UpperRange{7302,7302,1,4294961060},
   UpperRange{7303,7303,1,4294961115}, UpperRange{7304,7304,1,35266}, UpperRange{7306,7306,1,4294967295}, UpperRange{7545,7545,1,35332},
   UpperRange{7549,7549,1,3814}, UpperRange{7566,7566,1,35384}, UpperRange{7681,7829,2,4294967295}, UpperRange{7835,7835,1,4294967237},
   UpperRange{7841,7935,2,4294967295}, UpperRange{7936,7943,1,8}, UpperRange{7952,7957,1,8}, UpperRange{7968,7975,1,8},
   UpperRange{7984,7991,1,8}, UpperRange{8000,8005,1,8}, UpperRange{8017,8023,2,8}, UpperRange{8032,8039,1,8},
   UpperRange{8048,8049,1,74}, UpperRange{8050,8053,1,86}, UpperRange{8054,8055,1,100}, UpperRange{8056,8057,1,128}]

def upper_ranges6() -> List<&2, UpperRange>:
  [UpperRange{8058,8059,1,112}, UpperRange{8060,8061,1,126}, UpperRange{8112,8113,1,8}, UpperRange{8126,8126,1,4294960091},
   UpperRange{8144,8145,1,8}, UpperRange{8160,8161,1,8}, UpperRange{8165,8165,1,7}, UpperRange{8526,8526,1,4294967268},
   UpperRange{8560,8575,1,4294967280}, UpperRange{8580,8580,1,4294967295}, UpperRange{9424,9449,1,4294967270}, UpperRange{11312,11359,1,4294967248},
   UpperRange{11361,11361,1,4294967295}, UpperRange{11365,11365,1,4294956501}, UpperRange{11366,11366,1,4294956504}, UpperRange{11368,11372,2,4294967295},
   UpperRange{11379,11379,1,4294967295}, UpperRange{11382,11382,1,4294967295}, UpperRange{11393,11491,2,4294967295}, UpperRange{11500,11502,2,4294967295},
   UpperRange{11507,11507,1,4294967295}, UpperRange{11520,11557,1,4294960032}, UpperRange{11559,11559,1,4294960032}, UpperRange{11565,11565,1,4294960032}]

def upper_ranges7() -> List<&2, UpperRange>:
  [UpperRange{42561,42605,2,4294967295}, UpperRange{42625,42651,2,4294967295}, UpperRange{42787,42799,2,4294967295}, UpperRange{42803,42863,2,4294967295},
   UpperRange{42874,42876,2,4294967295}, UpperRange{42879,42887,2,4294967295}, UpperRange{42892,42892,1,4294967295}, UpperRange{42897,42899,2,4294967295},
   UpperRange{42900,42900,1,48}, UpperRange{42903,42921,2,4294967295}, UpperRange{42933,42947,2,4294967295}, UpperRange{42952,42954,2,4294967295},
   UpperRange{42957,42957,1,4294967295}, UpperRange{42961,42961,1,4294967295}, UpperRange{42967,42971,2,4294967295}, UpperRange{42998,42998,1,4294967295},
   UpperRange{43859,43859,1,4294966368}, UpperRange{43888,43967,1,4294928432}, UpperRange{65345,65370,1,4294967264}, UpperRange{66600,66639,1,4294967256},
   UpperRange{66776,66811,1,4294967256}, UpperRange{66967,66977,1,4294967257}, UpperRange{66979,66993,1,4294967257}, UpperRange{66995,67001,1,4294967257}]

def upper_ranges8() -> List<&2, UpperRange>:
  [UpperRange{67003,67004,1,4294967257}, UpperRange{68800,68850,1,4294967232}, UpperRange{68976,68997,1,4294967264}, UpperRange{71872,71903,1,4294967264},
   UpperRange{93792,93823,1,4294967264}, UpperRange{125218,125251,1,4294967262}]

def upper_ranges() -> List<&2, UpperRange>:
  List.concat(&2, UpperRange, [upper_ranges0(), upper_ranges1(), upper_ranges2(), upper_ranges3(), upper_ranges4(), upper_ranges5(), upper_ranges6(), upper_ranges7(), upper_ranges8()])

def expansions0() -> List<&2, Expansion>:
  [Expansion{223,"SS"}, Expansion{329,"ʼN"}, Expansion{496,"J̌"}, Expansion{912,"Ϊ́"},
   Expansion{944,"Ϋ́"}, Expansion{1415,"ԵՒ"}, Expansion{7830,"H̱"}, Expansion{7831,"T̈"},
   Expansion{7832,"W̊"}, Expansion{7833,"Y̊"}, Expansion{7834,"Aʾ"}, Expansion{8016,"Υ̓"},
   Expansion{8018,"Υ̓̀"}, Expansion{8020,"Υ̓́"}, Expansion{8022,"Υ̓͂"}, Expansion{8064,"ἈΙ"},
   Expansion{8065,"ἉΙ"}, Expansion{8066,"ἊΙ"}, Expansion{8067,"ἋΙ"}, Expansion{8068,"ἌΙ"},
   Expansion{8069,"ἍΙ"}, Expansion{8070,"ἎΙ"}, Expansion{8071,"ἏΙ"}, Expansion{8072,"ἈΙ"}]

def expansions1() -> List<&2, Expansion>:
  [Expansion{8073,"ἉΙ"}, Expansion{8074,"ἊΙ"}, Expansion{8075,"ἋΙ"}, Expansion{8076,"ἌΙ"},
   Expansion{8077,"ἍΙ"}, Expansion{8078,"ἎΙ"}, Expansion{8079,"ἏΙ"}, Expansion{8080,"ἨΙ"},
   Expansion{8081,"ἩΙ"}, Expansion{8082,"ἪΙ"}, Expansion{8083,"ἫΙ"}, Expansion{8084,"ἬΙ"},
   Expansion{8085,"ἭΙ"}, Expansion{8086,"ἮΙ"}, Expansion{8087,"ἯΙ"}, Expansion{8088,"ἨΙ"},
   Expansion{8089,"ἩΙ"}, Expansion{8090,"ἪΙ"}, Expansion{8091,"ἫΙ"}, Expansion{8092,"ἬΙ"},
   Expansion{8093,"ἭΙ"}, Expansion{8094,"ἮΙ"}, Expansion{8095,"ἯΙ"}, Expansion{8096,"ὨΙ"}]

def expansions2() -> List<&2, Expansion>:
  [Expansion{8097,"ὩΙ"}, Expansion{8098,"ὪΙ"}, Expansion{8099,"ὫΙ"}, Expansion{8100,"ὬΙ"},
   Expansion{8101,"ὭΙ"}, Expansion{8102,"ὮΙ"}, Expansion{8103,"ὯΙ"}, Expansion{8104,"ὨΙ"},
   Expansion{8105,"ὩΙ"}, Expansion{8106,"ὪΙ"}, Expansion{8107,"ὫΙ"}, Expansion{8108,"ὬΙ"},
   Expansion{8109,"ὭΙ"}, Expansion{8110,"ὮΙ"}, Expansion{8111,"ὯΙ"}, Expansion{8114,"ᾺΙ"},
   Expansion{8115,"ΑΙ"}, Expansion{8116,"ΆΙ"}, Expansion{8118,"Α͂"}, Expansion{8119,"Α͂Ι"},
   Expansion{8124,"ΑΙ"}, Expansion{8130,"ῊΙ"}, Expansion{8131,"ΗΙ"}, Expansion{8132,"ΉΙ"}]

def expansions3() -> List<&2, Expansion>:
  [Expansion{8134,"Η͂"}, Expansion{8135,"Η͂Ι"}, Expansion{8140,"ΗΙ"}, Expansion{8146,"Ϊ̀"},
   Expansion{8147,"Ϊ́"}, Expansion{8150,"Ι͂"}, Expansion{8151,"Ϊ͂"}, Expansion{8162,"Ϋ̀"},
   Expansion{8163,"Ϋ́"}, Expansion{8164,"Ρ̓"}, Expansion{8166,"Υ͂"}, Expansion{8167,"Ϋ͂"},
   Expansion{8178,"ῺΙ"}, Expansion{8179,"ΩΙ"}, Expansion{8180,"ΏΙ"}, Expansion{8182,"Ω͂"},
   Expansion{8183,"Ω͂Ι"}, Expansion{8188,"ΩΙ"}, Expansion{64256,"FF"}, Expansion{64257,"FI"},
   Expansion{64258,"FL"}, Expansion{64259,"FFI"}, Expansion{64260,"FFL"}, Expansion{64261,"ST"}]

def expansions4() -> List<&2, Expansion>:
  [Expansion{64262,"ST"}, Expansion{64275,"ՄՆ"}, Expansion{64276,"ՄԵ"}, Expansion{64277,"ՄԻ"},
   Expansion{64278,"ՎՆ"}, Expansion{64279,"ՄԽ"}]

def expansions() -> List<&2, Expansion>:
  List.concat(&2, Expansion, [expansions0(), expansions1(), expansions2(), expansions3(), expansions4()])

def word_ranges0() -> List<&2, WordRange>:
  [WordRange{170,170}, WordRange{178,179}, WordRange{181,181}, WordRange{185,186},
   WordRange{188,190}, WordRange{192,214}, WordRange{216,246}, WordRange{248,705},
   WordRange{710,721}, WordRange{736,740}, WordRange{748,748}, WordRange{750,750},
   WordRange{880,884}, WordRange{886,887}, WordRange{890,893}, WordRange{895,895},
   WordRange{902,902}, WordRange{904,906}, WordRange{908,908}, WordRange{910,929},
   WordRange{931,1013}, WordRange{1015,1153}, WordRange{1162,1327}, WordRange{1329,1366}]

def word_ranges1() -> List<&2, WordRange>:
  [WordRange{1369,1369}, WordRange{1376,1416}, WordRange{1488,1514}, WordRange{1519,1522},
   WordRange{1568,1610}, WordRange{1632,1641}, WordRange{1646,1647}, WordRange{1649,1747},
   WordRange{1749,1749}, WordRange{1765,1766}, WordRange{1774,1788}, WordRange{1791,1791},
   WordRange{1808,1808}, WordRange{1810,1839}, WordRange{1869,1957}, WordRange{1969,1969},
   WordRange{1984,2026}, WordRange{2036,2037}, WordRange{2042,2042}, WordRange{2048,2069},
   WordRange{2074,2074}, WordRange{2084,2084}, WordRange{2088,2088}, WordRange{2112,2136}]

def word_ranges2() -> List<&2, WordRange>:
  [WordRange{2144,2154}, WordRange{2160,2183}, WordRange{2185,2190}, WordRange{2208,2249},
   WordRange{2308,2361}, WordRange{2365,2365}, WordRange{2384,2384}, WordRange{2392,2401},
   WordRange{2406,2415}, WordRange{2417,2432}, WordRange{2437,2444}, WordRange{2447,2448},
   WordRange{2451,2472}, WordRange{2474,2480}, WordRange{2482,2482}, WordRange{2486,2489},
   WordRange{2493,2493}, WordRange{2510,2510}, WordRange{2524,2525}, WordRange{2527,2529},
   WordRange{2534,2545}, WordRange{2548,2553}, WordRange{2556,2556}, WordRange{2565,2570}]

def word_ranges3() -> List<&2, WordRange>:
  [WordRange{2575,2576}, WordRange{2579,2600}, WordRange{2602,2608}, WordRange{2610,2611},
   WordRange{2613,2614}, WordRange{2616,2617}, WordRange{2649,2652}, WordRange{2654,2654},
   WordRange{2662,2671}, WordRange{2674,2676}, WordRange{2693,2701}, WordRange{2703,2705},
   WordRange{2707,2728}, WordRange{2730,2736}, WordRange{2738,2739}, WordRange{2741,2745},
   WordRange{2749,2749}, WordRange{2768,2768}, WordRange{2784,2785}, WordRange{2790,2799},
   WordRange{2809,2809}, WordRange{2821,2828}, WordRange{2831,2832}, WordRange{2835,2856}]

def word_ranges4() -> List<&2, WordRange>:
  [WordRange{2858,2864}, WordRange{2866,2867}, WordRange{2869,2873}, WordRange{2877,2877},
   WordRange{2908,2909}, WordRange{2911,2913}, WordRange{2918,2927}, WordRange{2929,2935},
   WordRange{2947,2947}, WordRange{2949,2954}, WordRange{2958,2960}, WordRange{2962,2965},
   WordRange{2969,2970}, WordRange{2972,2972}, WordRange{2974,2975}, WordRange{2979,2980},
   WordRange{2984,2986}, WordRange{2990,3001}, WordRange{3024,3024}, WordRange{3046,3058},
   WordRange{3077,3084}, WordRange{3086,3088}, WordRange{3090,3112}, WordRange{3114,3129}]

def word_ranges5() -> List<&2, WordRange>:
  [WordRange{3133,3133}, WordRange{3160,3162}, WordRange{3165,3165}, WordRange{3168,3169},
   WordRange{3174,3183}, WordRange{3192,3198}, WordRange{3200,3200}, WordRange{3205,3212},
   WordRange{3214,3216}, WordRange{3218,3240}, WordRange{3242,3251}, WordRange{3253,3257},
   WordRange{3261,3261}, WordRange{3293,3294}, WordRange{3296,3297}, WordRange{3302,3311},
   WordRange{3313,3314}, WordRange{3332,3340}, WordRange{3342,3344}, WordRange{3346,3386},
   WordRange{3389,3389}, WordRange{3406,3406}, WordRange{3412,3414}, WordRange{3416,3425}]

def word_ranges6() -> List<&2, WordRange>:
  [WordRange{3430,3448}, WordRange{3450,3455}, WordRange{3461,3478}, WordRange{3482,3505},
   WordRange{3507,3515}, WordRange{3517,3517}, WordRange{3520,3526}, WordRange{3558,3567},
   WordRange{3585,3632}, WordRange{3634,3635}, WordRange{3648,3654}, WordRange{3664,3673},
   WordRange{3713,3714}, WordRange{3716,3716}, WordRange{3718,3722}, WordRange{3724,3747},
   WordRange{3749,3749}, WordRange{3751,3760}, WordRange{3762,3763}, WordRange{3773,3773},
   WordRange{3776,3780}, WordRange{3782,3782}, WordRange{3792,3801}, WordRange{3804,3807}]

def word_ranges7() -> List<&2, WordRange>:
  [WordRange{3840,3840}, WordRange{3872,3891}, WordRange{3904,3911}, WordRange{3913,3948},
   WordRange{3976,3980}, WordRange{4096,4138}, WordRange{4159,4169}, WordRange{4176,4181},
   WordRange{4186,4189}, WordRange{4193,4193}, WordRange{4197,4198}, WordRange{4206,4208},
   WordRange{4213,4225}, WordRange{4238,4238}, WordRange{4240,4249}, WordRange{4256,4293},
   WordRange{4295,4295}, WordRange{4301,4301}, WordRange{4304,4346}, WordRange{4348,4680},
   WordRange{4682,4685}, WordRange{4688,4694}, WordRange{4696,4696}, WordRange{4698,4701}]

def word_ranges8() -> List<&2, WordRange>:
  [WordRange{4704,4744}, WordRange{4746,4749}, WordRange{4752,4784}, WordRange{4786,4789},
   WordRange{4792,4798}, WordRange{4800,4800}, WordRange{4802,4805}, WordRange{4808,4822},
   WordRange{4824,4880}, WordRange{4882,4885}, WordRange{4888,4954}, WordRange{4969,4988},
   WordRange{4992,5007}, WordRange{5024,5109}, WordRange{5112,5117}, WordRange{5121,5740},
   WordRange{5743,5759}, WordRange{5761,5786}, WordRange{5792,5866}, WordRange{5870,5880},
   WordRange{5888,5905}, WordRange{5919,5937}, WordRange{5952,5969}, WordRange{5984,5996}]

def word_ranges9() -> List<&2, WordRange>:
  [WordRange{5998,6000}, WordRange{6016,6067}, WordRange{6103,6103}, WordRange{6108,6108},
   WordRange{6112,6121}, WordRange{6128,6137}, WordRange{6160,6169}, WordRange{6176,6264},
   WordRange{6272,6276}, WordRange{6279,6312}, WordRange{6314,6314}, WordRange{6320,6389},
   WordRange{6400,6430}, WordRange{6470,6509}, WordRange{6512,6516}, WordRange{6528,6571},
   WordRange{6576,6601}, WordRange{6608,6618}, WordRange{6656,6678}, WordRange{6688,6740},
   WordRange{6784,6793}, WordRange{6800,6809}, WordRange{6823,6823}, WordRange{6917,6963}]

def word_ranges10() -> List<&2, WordRange>:
  [WordRange{6981,6988}, WordRange{6992,7001}, WordRange{7043,7072}, WordRange{7086,7141},
   WordRange{7168,7203}, WordRange{7232,7241}, WordRange{7245,7293}, WordRange{7296,7306},
   WordRange{7312,7354}, WordRange{7357,7359}, WordRange{7401,7404}, WordRange{7406,7411},
   WordRange{7413,7414}, WordRange{7418,7418}, WordRange{7424,7615}, WordRange{7680,7957},
   WordRange{7960,7965}, WordRange{7968,8005}, WordRange{8008,8013}, WordRange{8016,8023},
   WordRange{8025,8025}, WordRange{8027,8027}, WordRange{8029,8029}, WordRange{8031,8061}]

def word_ranges11() -> List<&2, WordRange>:
  [WordRange{8064,8116}, WordRange{8118,8124}, WordRange{8126,8126}, WordRange{8130,8132},
   WordRange{8134,8140}, WordRange{8144,8147}, WordRange{8150,8155}, WordRange{8160,8172},
   WordRange{8178,8180}, WordRange{8182,8188}, WordRange{8304,8305}, WordRange{8308,8313},
   WordRange{8319,8329}, WordRange{8336,8348}, WordRange{8450,8450}, WordRange{8455,8455},
   WordRange{8458,8467}, WordRange{8469,8469}, WordRange{8473,8477}, WordRange{8484,8484},
   WordRange{8486,8486}, WordRange{8488,8488}, WordRange{8490,8493}, WordRange{8495,8505}]

def word_ranges12() -> List<&2, WordRange>:
  [WordRange{8508,8511}, WordRange{8517,8521}, WordRange{8526,8526}, WordRange{8528,8585},
   WordRange{9312,9371}, WordRange{9450,9471}, WordRange{10102,10131}, WordRange{11264,11492},
   WordRange{11499,11502}, WordRange{11506,11507}, WordRange{11517,11517}, WordRange{11520,11557},
   WordRange{11559,11559}, WordRange{11565,11565}, WordRange{11568,11623}, WordRange{11631,11631},
   WordRange{11648,11670}, WordRange{11680,11686}, WordRange{11688,11694}, WordRange{11696,11702},
   WordRange{11704,11710}, WordRange{11712,11718}, WordRange{11720,11726}, WordRange{11728,11734}]

def word_ranges13() -> List<&2, WordRange>:
  [WordRange{11736,11742}, WordRange{11823,11823}, WordRange{12293,12295}, WordRange{12321,12329},
   WordRange{12337,12341}, WordRange{12344,12348}, WordRange{12353,12438}, WordRange{12445,12447},
   WordRange{12449,12538}, WordRange{12540,12543}, WordRange{12549,12591}, WordRange{12593,12686},
   WordRange{12690,12693}, WordRange{12704,12735}, WordRange{12784,12799}, WordRange{12832,12841},
   WordRange{12872,12879}, WordRange{12881,12895}, WordRange{12928,12937}, WordRange{12977,12991},
   WordRange{13312,19903}, WordRange{19968,42124}, WordRange{42192,42237}, WordRange{42240,42508}]

def word_ranges14() -> List<&2, WordRange>:
  [WordRange{42512,42539}, WordRange{42560,42606}, WordRange{42623,42653}, WordRange{42656,42735},
   WordRange{42775,42783}, WordRange{42786,42888}, WordRange{42891,42957}, WordRange{42960,42961},
   WordRange{42963,42963}, WordRange{42965,42972}, WordRange{42994,43009}, WordRange{43011,43013},
   WordRange{43015,43018}, WordRange{43020,43042}, WordRange{43056,43061}, WordRange{43072,43123},
   WordRange{43138,43187}, WordRange{43216,43225}, WordRange{43250,43255}, WordRange{43259,43259},
   WordRange{43261,43262}, WordRange{43264,43301}, WordRange{43312,43334}, WordRange{43360,43388}]

def word_ranges15() -> List<&2, WordRange>:
  [WordRange{43396,43442}, WordRange{43471,43481}, WordRange{43488,43492}, WordRange{43494,43518},
   WordRange{43520,43560}, WordRange{43584,43586}, WordRange{43588,43595}, WordRange{43600,43609},
   WordRange{43616,43638}, WordRange{43642,43642}, WordRange{43646,43695}, WordRange{43697,43697},
   WordRange{43701,43702}, WordRange{43705,43709}, WordRange{43712,43712}, WordRange{43714,43714},
   WordRange{43739,43741}, WordRange{43744,43754}, WordRange{43762,43764}, WordRange{43777,43782},
   WordRange{43785,43790}, WordRange{43793,43798}, WordRange{43808,43814}, WordRange{43816,43822}]

def word_ranges16() -> List<&2, WordRange>:
  [WordRange{43824,43866}, WordRange{43868,43881}, WordRange{43888,44002}, WordRange{44016,44025},
   WordRange{44032,55203}, WordRange{55216,55238}, WordRange{55243,55291}, WordRange{63744,64109},
   WordRange{64112,64217}, WordRange{64256,64262}, WordRange{64275,64279}, WordRange{64285,64285},
   WordRange{64287,64296}, WordRange{64298,64310}, WordRange{64312,64316}, WordRange{64318,64318},
   WordRange{64320,64321}, WordRange{64323,64324}, WordRange{64326,64433}, WordRange{64467,64829},
   WordRange{64848,64911}, WordRange{64914,64967}, WordRange{65008,65019}, WordRange{65136,65140}]

def word_ranges17() -> List<&2, WordRange>:
  [WordRange{65142,65276}, WordRange{65296,65305}, WordRange{65313,65338}, WordRange{65345,65370},
   WordRange{65382,65470}, WordRange{65474,65479}, WordRange{65482,65487}, WordRange{65490,65495},
   WordRange{65498,65500}, WordRange{65536,65547}, WordRange{65549,65574}, WordRange{65576,65594},
   WordRange{65596,65597}, WordRange{65599,65613}, WordRange{65616,65629}, WordRange{65664,65786},
   WordRange{65799,65843}, WordRange{65856,65912}, WordRange{65930,65931}, WordRange{66176,66204},
   WordRange{66208,66256}, WordRange{66273,66299}, WordRange{66304,66339}, WordRange{66349,66378}]

def word_ranges18() -> List<&2, WordRange>:
  [WordRange{66384,66421}, WordRange{66432,66461}, WordRange{66464,66499}, WordRange{66504,66511},
   WordRange{66513,66517}, WordRange{66560,66717}, WordRange{66720,66729}, WordRange{66736,66771},
   WordRange{66776,66811}, WordRange{66816,66855}, WordRange{66864,66915}, WordRange{66928,66938},
   WordRange{66940,66954}, WordRange{66956,66962}, WordRange{66964,66965}, WordRange{66967,66977},
   WordRange{66979,66993}, WordRange{66995,67001}, WordRange{67003,67004}, WordRange{67008,67059},
   WordRange{67072,67382}, WordRange{67392,67413}, WordRange{67424,67431}, WordRange{67456,67461}]

def word_ranges19() -> List<&2, WordRange>:
  [WordRange{67463,67504}, WordRange{67506,67514}, WordRange{67584,67589}, WordRange{67592,67592},
   WordRange{67594,67637}, WordRange{67639,67640}, WordRange{67644,67644}, WordRange{67647,67669},
   WordRange{67672,67702}, WordRange{67705,67742}, WordRange{67751,67759}, WordRange{67808,67826},
   WordRange{67828,67829}, WordRange{67835,67867}, WordRange{67872,67897}, WordRange{67968,68023},
   WordRange{68028,68047}, WordRange{68050,68096}, WordRange{68112,68115}, WordRange{68117,68119},
   WordRange{68121,68149}, WordRange{68160,68168}, WordRange{68192,68222}, WordRange{68224,68255}]

def word_ranges20() -> List<&2, WordRange>:
  [WordRange{68288,68295}, WordRange{68297,68324}, WordRange{68331,68335}, WordRange{68352,68405},
   WordRange{68416,68437}, WordRange{68440,68466}, WordRange{68472,68497}, WordRange{68521,68527},
   WordRange{68608,68680}, WordRange{68736,68786}, WordRange{68800,68850}, WordRange{68858,68899},
   WordRange{68912,68921}, WordRange{68928,68965}, WordRange{68975,68997}, WordRange{69216,69246},
   WordRange{69248,69289}, WordRange{69296,69297}, WordRange{69314,69316}, WordRange{69376,69415},
   WordRange{69424,69445}, WordRange{69457,69460}, WordRange{69488,69505}, WordRange{69552,69579}]

def word_ranges21() -> List<&2, WordRange>:
  [WordRange{69600,69622}, WordRange{69635,69687}, WordRange{69714,69743}, WordRange{69745,69746},
   WordRange{69749,69749}, WordRange{69763,69807}, WordRange{69840,69864}, WordRange{69872,69881},
   WordRange{69891,69926}, WordRange{69942,69951}, WordRange{69956,69956}, WordRange{69959,69959},
   WordRange{69968,70002}, WordRange{70006,70006}, WordRange{70019,70066}, WordRange{70081,70084},
   WordRange{70096,70106}, WordRange{70108,70108}, WordRange{70113,70132}, WordRange{70144,70161},
   WordRange{70163,70187}, WordRange{70207,70208}, WordRange{70272,70278}, WordRange{70280,70280}]

def word_ranges22() -> List<&2, WordRange>:
  [WordRange{70282,70285}, WordRange{70287,70301}, WordRange{70303,70312}, WordRange{70320,70366},
   WordRange{70384,70393}, WordRange{70405,70412}, WordRange{70415,70416}, WordRange{70419,70440},
   WordRange{70442,70448}, WordRange{70450,70451}, WordRange{70453,70457}, WordRange{70461,70461},
   WordRange{70480,70480}, WordRange{70493,70497}, WordRange{70528,70537}, WordRange{70539,70539},
   WordRange{70542,70542}, WordRange{70544,70581}, WordRange{70583,70583}, WordRange{70609,70609},
   WordRange{70611,70611}, WordRange{70656,70708}, WordRange{70727,70730}, WordRange{70736,70745}]

def word_ranges23() -> List<&2, WordRange>:
  [WordRange{70751,70753}, WordRange{70784,70831}, WordRange{70852,70853}, WordRange{70855,70855},
   WordRange{70864,70873}, WordRange{71040,71086}, WordRange{71128,71131}, WordRange{71168,71215},
   WordRange{71236,71236}, WordRange{71248,71257}, WordRange{71296,71338}, WordRange{71352,71352},
   WordRange{71360,71369}, WordRange{71376,71395}, WordRange{71424,71450}, WordRange{71472,71483},
   WordRange{71488,71494}, WordRange{71680,71723}, WordRange{71840,71922}, WordRange{71935,71942},
   WordRange{71945,71945}, WordRange{71948,71955}, WordRange{71957,71958}, WordRange{71960,71983}]

def word_ranges24() -> List<&2, WordRange>:
  [WordRange{71999,71999}, WordRange{72001,72001}, WordRange{72016,72025}, WordRange{72096,72103},
   WordRange{72106,72144}, WordRange{72161,72161}, WordRange{72163,72163}, WordRange{72192,72192},
   WordRange{72203,72242}, WordRange{72250,72250}, WordRange{72272,72272}, WordRange{72284,72329},
   WordRange{72349,72349}, WordRange{72368,72440}, WordRange{72640,72672}, WordRange{72688,72697},
   WordRange{72704,72712}, WordRange{72714,72750}, WordRange{72768,72768}, WordRange{72784,72812},
   WordRange{72818,72847}, WordRange{72960,72966}, WordRange{72968,72969}, WordRange{72971,73008}]

def word_ranges25() -> List<&2, WordRange>:
  [WordRange{73030,73030}, WordRange{73040,73049}, WordRange{73056,73061}, WordRange{73063,73064},
   WordRange{73066,73097}, WordRange{73112,73112}, WordRange{73120,73129}, WordRange{73440,73458},
   WordRange{73474,73474}, WordRange{73476,73488}, WordRange{73490,73523}, WordRange{73552,73561},
   WordRange{73648,73648}, WordRange{73664,73684}, WordRange{73728,74649}, WordRange{74752,74862},
   WordRange{74880,75075}, WordRange{77712,77808}, WordRange{77824,78895}, WordRange{78913,78918},
   WordRange{78944,82938}, WordRange{82944,83526}, WordRange{90368,90397}, WordRange{90416,90425}]

def word_ranges26() -> List<&2, WordRange>:
  [WordRange{92160,92728}, WordRange{92736,92766}, WordRange{92768,92777}, WordRange{92784,92862},
   WordRange{92864,92873}, WordRange{92880,92909}, WordRange{92928,92975}, WordRange{92992,92995},
   WordRange{93008,93017}, WordRange{93019,93025}, WordRange{93027,93047}, WordRange{93053,93071},
   WordRange{93504,93548}, WordRange{93552,93561}, WordRange{93760,93846}, WordRange{93952,94026},
   WordRange{94032,94032}, WordRange{94099,94111}, WordRange{94176,94177}, WordRange{94179,94179},
   WordRange{94208,100343}, WordRange{100352,101589}, WordRange{101631,101640}, WordRange{110576,110579}]

def word_ranges27() -> List<&2, WordRange>:
  [WordRange{110581,110587}, WordRange{110589,110590}, WordRange{110592,110882}, WordRange{110898,110898},
   WordRange{110928,110930}, WordRange{110933,110933}, WordRange{110948,110951}, WordRange{110960,111355},
   WordRange{113664,113770}, WordRange{113776,113788}, WordRange{113792,113800}, WordRange{113808,113817},
   WordRange{118000,118009}, WordRange{119488,119507}, WordRange{119520,119539}, WordRange{119648,119672},
   WordRange{119808,119892}, WordRange{119894,119964}, WordRange{119966,119967}, WordRange{119970,119970},
   WordRange{119973,119974}, WordRange{119977,119980}, WordRange{119982,119993}, WordRange{119995,119995}]

def word_ranges28() -> List<&2, WordRange>:
  [WordRange{119997,120003}, WordRange{120005,120069}, WordRange{120071,120074}, WordRange{120077,120084},
   WordRange{120086,120092}, WordRange{120094,120121}, WordRange{120123,120126}, WordRange{120128,120132},
   WordRange{120134,120134}, WordRange{120138,120144}, WordRange{120146,120485}, WordRange{120488,120512},
   WordRange{120514,120538}, WordRange{120540,120570}, WordRange{120572,120596}, WordRange{120598,120628},
   WordRange{120630,120654}, WordRange{120656,120686}, WordRange{120688,120712}, WordRange{120714,120744},
   WordRange{120746,120770}, WordRange{120772,120779}, WordRange{120782,120831}, WordRange{122624,122654}]

def word_ranges29() -> List<&2, WordRange>:
  [WordRange{122661,122666}, WordRange{122928,122989}, WordRange{123136,123180}, WordRange{123191,123197},
   WordRange{123200,123209}, WordRange{123214,123214}, WordRange{123536,123565}, WordRange{123584,123627},
   WordRange{123632,123641}, WordRange{124112,124139}, WordRange{124144,124153}, WordRange{124368,124397},
   WordRange{124400,124410}, WordRange{124896,124902}, WordRange{124904,124907}, WordRange{124909,124910},
   WordRange{124912,124926}, WordRange{124928,125124}, WordRange{125127,125135}, WordRange{125184,125251},
   WordRange{125259,125259}, WordRange{125264,125273}, WordRange{126065,126123}, WordRange{126125,126127}]

def word_ranges30() -> List<&2, WordRange>:
  [WordRange{126129,126132}, WordRange{126209,126253}, WordRange{126255,126269}, WordRange{126464,126467},
   WordRange{126469,126495}, WordRange{126497,126498}, WordRange{126500,126500}, WordRange{126503,126503},
   WordRange{126505,126514}, WordRange{126516,126519}, WordRange{126521,126521}, WordRange{126523,126523},
   WordRange{126530,126530}, WordRange{126535,126535}, WordRange{126537,126537}, WordRange{126539,126539},
   WordRange{126541,126543}, WordRange{126545,126546}, WordRange{126548,126548}, WordRange{126551,126551},
   WordRange{126553,126553}, WordRange{126555,126555}, WordRange{126557,126557}, WordRange{126559,126559}]

def word_ranges31() -> List<&2, WordRange>:
  [WordRange{126561,126562}, WordRange{126564,126564}, WordRange{126567,126570}, WordRange{126572,126578},
   WordRange{126580,126583}, WordRange{126585,126588}, WordRange{126590,126590}, WordRange{126592,126601},
   WordRange{126603,126619}, WordRange{126625,126627}, WordRange{126629,126633}, WordRange{126635,126651},
   WordRange{127232,127244}, WordRange{130032,130041}, WordRange{131072,173791}, WordRange{173824,177977},
   WordRange{177984,178205}, WordRange{178208,183969}, WordRange{183984,191456}, WordRange{191472,192093},
   WordRange{194560,195101}, WordRange{196608,201546}, WordRange{201552,205743}]

def word_ranges() -> List<&2, WordRange>:
  List.concat(&2, WordRange, [word_ranges0(), word_ranges1(), word_ranges2(), word_ranges3(), word_ranges4(), word_ranges5(), word_ranges6(), word_ranges7(), word_ranges8(), word_ranges9(), word_ranges10(), word_ranges11(), word_ranges12(), word_ranges13(), word_ranges14(), word_ranges15(), word_ranges16(), word_ranges17(), word_ranges18(), word_ranges19(), word_ranges20(), word_ranges21(), word_ranges22(), word_ranges23(), word_ranges24(), word_ranges25(), word_ranges26(), word_ranges27(), word_ranges28(), word_ranges29(), word_ranges30(), word_ranges31()])

def apply_upper(+code: U32, mappings: List<&2, UpperRange>) -> String:
  match mappings:
    case Nil{}: Char.show(Chr{code})
    case UpperRange{+first, last, step, delta} <> rest:
      Lex.select(String, U32.is_lt(code, first), _ => Char.show(Chr{code}),
        _ => Lex.select(String, U32.is_le(code, last) && U32.is_eq(U32.mod(U32.sub(code, first), step), 0),
          _ => Char.show(Chr{U32.add(code, delta)}), _ => apply_upper(code, rest)))

def find_expansion(+code: U32, entries: List<&2, Expansion>) -> Maybe<&2, String>:
  match entries:
    case Nil{}: None{}
    case Expansion{+id, value} <> rest:
      Lex.select(Maybe<&2, String>, U32.is_lt(code, id), _ => None{},
        _ => Lex.select(Maybe<&2, String>, U32.is_eq(code, id), _ => Some{value}, _ => find_expansion(code, rest)))

def upper(+code: U32) -> String:
  Lex.select(String, U32.is_lt(code, 128), _ => Char.show(Char.to_upper(Chr{code})),
    _ => Text.value_or(find_expansion(code, expansions()), apply_upper(code, upper_ranges())))

def find_word(+code: U32, entries: List<&2, WordRange>) -> Bool:
  match entries:
    case Nil{}: False{}
    case WordRange{first, last} <> rest:
      Lex.select(Bool, U32.is_lt(code, first), _ => False{},
        _ => U32.is_le(code, last) || find_word(code, rest))

def word(+code: U32) -> Bool:
  Lex.select(Bool, U32.is_lt(code, 128), _ =>
    Char.is_alpha(Chr{code}) || Char.is_digit(Chr{code}) || U32.is_eq(code, 95),
    _ => find_word(code, word_ranges()))
