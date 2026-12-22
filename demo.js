/* ============ demo mode ============
   Loaded only when the URL says #demo. Everything here is invented: the people, the
   entries, the arguments. It is handed to makeLocalSb as a seed, and a seeded local
   client never writes to localStorage — so a demo runs entirely in memory, touches
   nothing real, and resets on refresh.

   Covers are drawn rather than fetched. Real posters would need a TMDB key at page
   load and would break the moment one path went stale; these always render, work
   offline, and are in the app's own palette. Anything added through search during a
   demo gets its real poster as normal. */

const INK = "#151320";
const poster = (title, a, b) => "data:image/svg+xml," + encodeURIComponent(
  `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 300">
    <defs><linearGradient id="g" x1="0" y1="0" x2="0.4" y2="1">
      <stop offset="0" stop-color="${a}"/><stop offset="1" stop-color="${b}"/></linearGradient></defs>
    <rect width="200" height="300" fill="url(#g)"/>
    <text x="16" y="272" font-family="Outfit,Trebuchet MS,sans-serif" font-weight="800"
      font-size="19" fill="${INK}" opacity=".92">${title.replace(/[<&>]/g,"")}</text>
  </svg>`);

const day = n => { const d = new Date(Date.now() - n * 864e5);
  return new Date(d - d.getTimezoneOffset() * 6e4).toISOString().slice(0, 10); };
const ago = n => new Date(Date.now() - n * 864e5).toISOString();
const soon = n => day(-n);

/* id, kind, title, year, creator, length, two colours */
const WORKS = [
  ["film:1","film","Heat","1995","Michael Mann",170,"#FF8E6E","#D8604A"],
  ["film:2","film","Thief","1981","Michael Mann",123,"#F5A3C7","#C97BA0"],
  ["film:3","film","Collateral","2004","Michael Mann",120,"#B9A6FF","#8B79D6"],
  ["film:4","film","The Insider","1999","Michael Mann",157,"#FFB36B","#D68B45"],
  ["film:5","film","Sexy Beast","2000","Jonathan Glazer",89,"#9EF0C9","#66C79B"],
  ["film:6","film","The Zone of Interest","2023","Jonathan Glazer",105,"#7A7590","#4E4A60"],
  ["film:7","film","Past Lives","2023","Celine Song",105,"#FFE86A","#D6BE3E"],
  ["film:8","film","Aftersun","2022","Charlotte Wells",102,"#8FD3FF","#5FA5D6"],
  ["film:9","film","Michael Clayton","2007","Tony Gilroy",119,"#FF8E6E","#C96A52"],
  ["tv:1","tv","The Wire","2002","David Simon",59,"#9EF0C9","#5FB994"],
  ["tv:2","tv","The Leftovers","2014","Damon Lindelof",58,"#B9A6FF","#7E6DC4"],
  ["tv:3","tv","Slow Horses","2022","Will Smith",48,"#FFB36B","#CF8A48"],
  ["book:1","book","Dune","1965","Frank Herbert",412,"#FFE86A","#CBB13B"],
  ["book:2","book","Pachinko","2017","Min Jin Lee",496,"#F5A3C7","#C0779B"],
  ["book:3","book","Trust","2022","Hernan Diaz",416,"#8FD3FF","#5C9CC4"],
  ["game:1","game","Outer Wilds","2019","Mobius Digital",22,"#9EF0C9","#5AAE89"],
  ["game:2","game","Disco Elysium","2019","ZA/UM",30,"#B9A6FF","#8271CC"],
  /* a few horror titles, so the Halloween season has something on its calendar */
  ["film:30","film","The Thing","1982","John Carpenter",109,"#8FD3FF","#4E7E9C"],
  ["film:31","film","Hereditary","2018","Ari Aster",127,"#FF8E6E","#9C4636"],
  ["film:32","film","The Witch","2015","Robert Eggers",92,"#9EF0C9","#4F7E66"],
  ["tv:30","tv","The Haunting of Hill House","2018","Mike Flanagan",10,"#B9A6FF","#5E4E96"],
  ["book:30","book","Mexican Gothic","2020","Silvia Moreno-Garcia",301,"#F5A3C7","#9C5376"],
  /* the rest of two directors' films, so a director's page has gaps to fill */
  ["film:40","film","Manhunter","1986","Michael Mann",120,"#8FD3FF","#4F7FA6"],
  ["film:41","film","The Last of the Mohicans","1992","Michael Mann",112,"#9EF0C9","#4E8A6C"],
  ["film:42","film","Ali","2001","Michael Mann",157,"#FFB36B","#B97A3E"],
  ["film:43","film","Miami Vice","2006","Michael Mann",132,"#B9A6FF","#6E5FB0"],
  ["film:44","film","Public Enemies","2009","Michael Mann",140,"#7A7590","#4A465C"],
  ["film:45","film","Ferrari","2023","Michael Mann",130,"#FF8E6E","#B8473A"],
  ["film:46","film","Birth","2004","Jonathan Glazer",100,"#FFE86A","#B9A23A"],
  ["film:47","film","Under the Skin","2013","Jonathan Glazer",108,"#7A7590","#2E2B3A"],
  /* a book put down partway, and the one after Dune */
  ["book:4","book","The Overstory","2018","Richard Powers",502,"#9EF0C9","#4F8A6A"],
  ["book:5","book","Dune Messiah","1969","Frank Herbert",256,"#FFB36B","#C98C3E"],
];
const COMING = [
  ["film:20","film","The Bride!","2026","Maggie Gyllenhaal",0,"#FF8E6E","#C96A52", soon(38)],
  ["game:20","game","Ghost of Yotei","2026","Sucker Punch",0,"#8FD3FF","#5B9AC6", soon(72)],
];

/* "something tense", "something by him" — genre and director are how the pick chips
   narrow a shelf, so the demo carries them or the chips have nothing to offer */
const GENRES = {
  "film:1":["Crime","Thriller"], "film:2":["Crime","Drama"], "film:3":["Thriller","Crime"],
  "film:4":["Drama","Thriller"], "film:5":["Crime","Comedy"], "film:6":["Drama","History"],
  "film:7":["Drama","Romance"], "film:8":["Drama"], "film:9":["Thriller","Drama"],
  "tv:1":["Crime","Drama"], "tv:2":["Drama","Mystery"], "tv:3":["Thriller","Comedy"],
  "book:1":["Science fiction"], "book:2":["Drama","History"], "book:3":["Drama","History"],
  "game:1":["Adventure","Mystery"], "game:2":["Role-playing","Mystery"],
  "film:20":["Horror","Romance"], "game:20":["Adventure","Action"],
  "film:30":["Horror","Science Fiction"], "film:31":["Horror","Drama"], "film:32":["Horror","Mystery"],
  "tv:30":["Drama","Horror","Mystery"], "book:30":["Horror fiction","Gothic"],
  "film:40":["Crime","Thriller"], "film:41":["Adventure","Drama"], "film:42":["Drama"], "film:43":["Crime","Action"],
  "film:44":["Crime","Drama"], "film:45":["Drama"], "film:46":["Drama","Mystery"], "film:47":["Science Fiction","Horror"],
  "book:4":["Literary fiction"], "book:5":["Science fiction"],
};
/* what the pick wheel shows under a spun title — the shelf's things, since those are
   what the wheel lands on. Written for the demo, not lifted from anywhere. */
const ABOUT = {
  "film:1":"A crew of meticulous thieves in Los Angeles and the detective obsessed with catching them circle each other until a job goes wrong and both men have to decide what they're willing to lose.",
  "film:6":"The commandant of Auschwitz and his wife build a dream life for their family in a house and garden next to the camp wall.",
  "film:7":"Two childhood friends from Seoul, separated when one family emigrates, meet again in New York twenty-four years later for one week.",
  "film:8":"On a holiday in Turkey at the end of the nineties, an eleven-year-old and her young father share a few days she will spend years trying to understand.",
  "film:32":"In 1630s New England a family banished from their settlement build a farm at the edge of a forest, and begin to come apart when their baby vanishes.",
  "tv:1":"Baltimore, one institution at a time: a police wiretap on a drug crew, the docks, city hall, the schools and the newspaper, seen from both sides.",
  "book:1":"On the desert planet Arrakis, the only source of the most valuable substance in the universe, a young heir is drawn into a war for the planet and its people.",
  "book:2":"Four generations of a Korean family who move to Japan in the early twentieth century, and the choices that follow them through the century.",
  "game:1":"An archaeologist in a tiny wooden spaceship explores a solar system caught in a twenty-two-minute loop that ends, every time, with the sun going out.",
  "film:2":"A professional safecracker who works alone and plans everything wants one last score so he can buy a normal life — and takes a job from the one man he shouldn't.",
  "film:4":"A tobacco company scientist is pushed out and decides to talk on television about what his old employer knew. A news producer tries to get the interview on air before the lawyers bury it.",
  "tv:2":"Three years after two percent of the world's population vanished without a trace, a police chief in a small New York town tries to hold his family and his town together as both come apart.",
  "book:3":"A Gilded Age financier's fortune, told four times over — a novel, a memoir, a draft, a diary — each version of the story undercutting the one before it.",
  "game:2":"You wake up in a wrecked hostel room with no memory and a dead man hanging in the yard. You're a detective, apparently. Your own head argues with you about everything.",
  "film:20":"A lonely Frankenstein asks a pioneering scientist to build him a companion in 1930s Chicago, and what she brings back to life has plans of her own.",
  "game:20":"An open-world samurai story set in the far north of Japan around 1603, following a lone warrior hunting the gang that destroyed her family.",
};
/* who's in them, so Finished can show your favourites with a given actor */
const CAST = {
  "film:1":"Al Pacino, Robert De Niro, Val Kilmer, Tom Sizemore",
  "film:2":"James Caan, Tuesday Weld, Willie Nelson, Jim Belushi",
  "film:3":"Tom Cruise, Jamie Foxx, Jada Pinkett Smith, Mark Ruffalo",
  "film:4":"Al Pacino, Russell Crowe, Christopher Plummer, Diane Venora",
  "film:5":"Ray Winstone, Ben Kingsley, Ian McShane, Amanda Redman",
  "film:6":"Christian Friedel, Sandra Hüller",
  "film:7":"Greta Lee, Teo Yoo, John Magaro",
  "film:8":"Paul Mescal, Frankie Corio, Celia Rowlson-Hall",
  "film:9":"George Clooney, Tilda Swinton, Tom Wilkinson, Sydney Pollack",
  "film:30":"Kurt Russell, Wilford Brimley, Keith David",
  "film:31":"Toni Collette, Alex Wolff, Milly Shapiro, Gabriel Byrne",
  "film:32":"Anya Taylor-Joy, Ralph Ineson, Kate Dickie",
  "tv:1":"Dominic West, Idris Elba, Wendell Pierce, Lance Reddick",
  "tv:2":"Justin Theroux, Carrie Coon, Christopher Eccleston, Amy Brenneman",
  "tv:3":"Gary Oldman, Jack Lowden, Kristin Scott Thomas, Saskia Reeves",
  "tv:30":"Carla Gugino, Michiel Huisman, Elizabeth Reaser, Victoria Pedretti",
};
/* Dune's six, the way the series lookup hands them back: the first two are in the demo,
   the rest are only names */
const DUNE = { name:"Dune", parts:[["Dune","1965","book:1"],["Dune Messiah","1969","book:5"],["Children of Dune","1976"],
  ["God Emperor of Dune","1981"],["Heretics of Dune","1984"],["Chapterhouse: Dune","1985"]].map(([title, year, id], i) => ({ title, year, n:i + 1, ...(id ? { id } : {}) })) };
/* REAL_COVERS: filled in by tools/demo-covers.mjs */
const REAL_COVERS = {"film:1":"https://image.tmdb.org/t/p/w342/umSVjVdbVwtx5ryCA2QXL44Durm.jpg",
  "film:2":"https://image.tmdb.org/t/p/w342/bpjRGwfYJ71bU0hNhLIz7g3t6Oy.jpg",
  "film:3":"https://image.tmdb.org/t/p/w342/nV5316WUsVij8sVXLCF1g7TFitg.jpg",
  "film:4":"https://image.tmdb.org/t/p/w342/3BYhikNhkWALAbpAdoL0rcBrl5A.jpg",
  "film:5":"https://image.tmdb.org/t/p/w342/xTfCZTzhgHNAR1pf5D49WH4buI5.jpg",
  "film:6":"https://image.tmdb.org/t/p/w342/hUu9zyZmDd8VZegKi1iK1Vk0RYS.jpg",
  "film:7":"https://image.tmdb.org/t/p/w342/k3waqVXSnvCZWfJYNtdamTgTtTA.jpg",
  "film:8":"https://image.tmdb.org/t/p/w342/evKz85EKouVbIr51zy5fOtpNRPg.jpg",
  "film:9":"https://image.tmdb.org/t/p/w342/hhkW4yVIGo8Bee3UITKvqOvhNMG.jpg",
  "tv:1":"https://image.tmdb.org/t/p/w342/4lbclFySvugI51fwsyxBTOm4DqK.jpg",
  "tv:2":"https://image.tmdb.org/t/p/w342/NKJdryIFHr245Umq6gXsf7oULW.jpg",
  "tv:3":"https://image.tmdb.org/t/p/w342/AdYr4DjOgXvDUMwu6vEhZy1Rnxk.jpg",
  "book:1":"https://covers.openlibrary.org/b/id/11481354-L.jpg",
  "book:2":"https://covers.openlibrary.org/b/id/8044605-L.jpg",
  "book:3":"https://covers.openlibrary.org/b/id/12742248-L.jpg",
  "game:1":"https://images.igdb.com/igdb/image/upload/t_cover_big/co65ac.jpg",
  "game:2":"https://images.igdb.com/igdb/image/upload/t_cover_big/co9j3v.jpg",
  "film:30":"https://image.tmdb.org/t/p/w342/tzGY49kseSE9QAKk47uuDGwnSCu.jpg",
  "film:31":"https://image.tmdb.org/t/p/w342/4GFPuL14eXi66V96xBWY73Y9PfR.jpg",
  "film:32":"https://image.tmdb.org/t/p/w342/zap5hpFCWSvdWSuPGAQyjUv2wAC.jpg",
  "tv:30":"https://image.tmdb.org/t/p/w342/nWPZb800NCGiDPNGsKCfY0w44Z2.jpg",
  "book:30":"https://covers.openlibrary.org/b/id/10239163-L.jpg",
  "film:40":"https://image.tmdb.org/t/p/w342/6rb24x39vV8n5301IelC8rCPJTH.jpg",
  "film:41":"https://image.tmdb.org/t/p/w342/qzJMPWRtZveBkxXOv3ucWhoJuyj.jpg",
  "film:42":"https://image.tmdb.org/t/p/w342/32l3FaCzs8cXWps6hkgNJAcOsP.jpg",
  "film:43":"https://image.tmdb.org/t/p/w342/iJPSls4taB09EUKtLj6FjFSprb3.jpg",
  "film:44":"https://image.tmdb.org/t/p/w342/3KgtekisQBrHRsm2cD5UOB6Ce3k.jpg",
  "film:45":"https://image.tmdb.org/t/p/w342/LyCOcGqOTyTmaXu2TK8LfGveIb.jpg",
  "film:46":"https://image.tmdb.org/t/p/w342/z70iQ61WqhxETAz8ar2oD8pkIM.jpg",
  "film:47":"https://image.tmdb.org/t/p/w342/55wmcXJIDYITr7JDijJTdvwSaAv.jpg",
  "book:4":"https://covers.openlibrary.org/b/id/8758252-L.jpg",
  "book:5":"https://covers.openlibrary.org/b/id/980253-L.jpg",
  "film:20":"https://image.tmdb.org/t/p/w342/lV8YHwGkYZsm6EfIqnhaSz2avKt.jpg",
  "game:20":"https://images.igdb.com/igdb/image/upload/t_cover_big/co9coo.jpg"};
/* /REAL_COVERS */
/* REAL_BACKDROPS: filled in by tools/demo-covers.mjs */
const REAL_BACKDROPS = {"film:1":"https://image.tmdb.org/t/p/w780/uI22JkEMediWyiRqhllNqeeGtW0.jpg",
  "film:2":"https://image.tmdb.org/t/p/w780/3pYudqkEC8rkjqpBw8pqoLUtGHe.jpg",
  "film:3":"https://image.tmdb.org/t/p/w780/qVzmXKKOTtd3szkiCheCNrfa394.jpg",
  "film:4":"https://image.tmdb.org/t/p/w780/2GIr0LArTvO33HQVPEdp49FLdNV.jpg",
  "film:5":"https://image.tmdb.org/t/p/w780/yYUGy4MDM6jbJoamlfo3HT6Guhy.jpg",
  "film:6":"https://image.tmdb.org/t/p/w780/pnTSOKcYnvdpQNQElAtJM1rWOxH.jpg",
  "film:7":"https://image.tmdb.org/t/p/w780/7HR38hMBl23lf38MAN63y4pKsHz.jpg",
  "film:8":"https://image.tmdb.org/t/p/w780/4jdduww9j5RyzO4ITRcuBFhqNN1.jpg",
  "film:9":"https://image.tmdb.org/t/p/w780/8j6GP3wOkUDIC7DZDsAyaDsr1el.jpg",
  "tv:1":"https://image.tmdb.org/t/p/w780/aQTtua5pG490fMfeKgtYg5B853e.jpg",
  "tv:2":"https://image.tmdb.org/t/p/w780/rK9D7R4nzG3YGBktQY7VD5tGdtb.jpg",
  "tv:3":"https://image.tmdb.org/t/p/w780/gPQppUnLx9vqPDLz3WwZ2HJsNbt.jpg",
  "film:30":"https://image.tmdb.org/t/p/w780/r9leYNa8nTRCceZrZhP1DXkgKVb.jpg",
  "film:31":"https://image.tmdb.org/t/p/w780/pS9Aub8MPyQbENblGD8mHeaqMuv.jpg",
  "film:32":"https://image.tmdb.org/t/p/w780/zi2oYYNSSv7t44iSt5YrxHX9PYs.jpg",
  "tv:30":"https://image.tmdb.org/t/p/w780/dQF17lG4OZ3pC4QD9iNjaMS96gO.jpg",
  "film:40":"https://image.tmdb.org/t/p/w780/zOO8GRa02x9o1iGOIIAJD50YcMW.jpg",
  "film:41":"https://image.tmdb.org/t/p/w780/mhpDSuNyHPMsccI7zISEaskTgOQ.jpg",
  "film:42":"https://image.tmdb.org/t/p/w780/sdWxVWhnJBiMq9N2ikfOmxeozKh.jpg",
  "film:43":"https://image.tmdb.org/t/p/w780/jYhMlpOJMIiDTGcwZsKikZ7FShq.jpg",
  "film:44":"https://image.tmdb.org/t/p/w780/rlKB2moKVOPasy4Dr19QluzbJgA.jpg",
  "film:45":"https://image.tmdb.org/t/p/w780/du11oPPbEoDnUpiREO5tUg47rJd.jpg",
  "film:46":"https://image.tmdb.org/t/p/w780/ueXO7FqIECtcPbpPSw87hiFlrSA.jpg",
  "film:47":"https://image.tmdb.org/t/p/w780/eS5OdKN3kRZXQbWRSSCJ4Gh0z26.jpg",
  "film:20":"https://image.tmdb.org/t/p/w780/uXgWbwxmCW6XZ3ylRThk9Sqhwwq.jpg",
  "game:1":"https://images.igdb.com/igdb/image/upload/t_screenshot_big/ar3nua.jpg",
  "game:2":"https://images.igdb.com/igdb/image/upload/t_screenshot_big/ar3ct1.jpg",
  "game:20":"https://images.igdb.com/igdb/image/upload/t_screenshot_big/ar4u71.jpg"};
/* /REAL_BACKDROPS */
const works = {};
for (const [id,kind,title,year,creator,length,a,b,release] of [...WORKS, ...COMING]) {
  works[id] = { id, kind, title, year, creator, length, cover:REAL_COVERS[id] || poster(title, a, b),
    meta:{ genres:GENRES[id] || [], ...(ABOUT[id] ? { overview:ABOUT[id] } : {}), ...(REAL_BACKDROPS[id] ? { backdrop:REAL_BACKDROPS[id] } : {}) },
    credits:{ director:creator, ...(CAST[id] ? { cast:CAST[id] } : {}) }, ...(release ? { release } : {}) };
}
/* a show that's still going, so "This week on TV" has something in it */
works["tv:3"].meta.next_ep = { last:{ s:5, e:3, air:day(1), name:"Hello Goodbye" }, next:{ s:5, e:4, air:day(-6), name:"" } };
works["book:1"].meta.series = DUNE; works["book:5"].meta.series = DUNE;

const PEOPLE = [
  { id:"u-mo",   handle:"mo",   avatar:{ blob:"2-0", tbg:11 }, bio:"Watches everything twice.", goals:{ "2026":{ film:12, tv:6 } } },
  { id:"u-ali",  handle:"ali",  avatar:{ blob:"3-0", tbg:12 }, bio:"Books mostly. Films under duress.", goals:{ "2026":8 } },
  { id:"u-cass", handle:"cass", avatar:{ blob:"5-1", tbg:13 }, bio:"", goals:{ "2026":9 } },
  { id:"u-rue",  handle:"rue",  avatar:{ blob:"4-1", tbg:10 }, bio:"Here for the arguments." },
  /* not in the room and not followed: what "everyone" on the Feed looks like */
  { id:"u-juno", handle:"juno", bio:"Cinema twice a week." },
  { id:"u-pip",  handle:"pip",  bio:"Reading my way through the shortlist." },
];

/* user, work, score (half-stars 1..10), days ago, note, tags */
const LOG = [
  ["u-juno","film:7",10,1,"Cried at the bar scene. Cried again on the tram home.",["the writing"]],
  ["u-juno","film:3",8,2,"Tom Cruise as a grey suit with a gun. Somehow it works.",["the look"]],
  ["u-pip","book:2",10,2,"Four generations and not a wasted page.",["the writing"]],
  ["u-pip","film:6",7,3,"The sound design did more than the pictures.",["the score"]],
  ["me","film:1",9,3,"Still the best shootout ever put on film. The diner scene is the whole thing in six minutes.",["the writing","the look"]],
  ["u-mo","film:1",9,4,"Two men explaining themselves to each other over coffee. Perfect.",["the writing"]],
  ["u-ali","film:1",6,9,"Long.",["the look"]],
  ["u-cass","film:1",8,6,"",["the score"]],
  ["u-rue","film:1",10,2,"I will not be taking questions.",["the writing","the acting"]],

  ["me","film:6",9,8,"Sound design doing all the work. I've thought about it every day since.",["the sound","the direction"]],
  ["u-mo","film:6",9,7,"",["the sound"]],
  ["u-ali","film:6",4,5,"Admired it. Never want to see it again.",["the direction"]],
  ["u-cass","film:6",3,4,"Didn't land for me at all.",[]],
  ["u-rue","film:6",9,6,"The best thing anyone made that year.",["the sound","the direction"]],

  ["me","film:7",8,14,"Quiet and enormous.",["the writing","the acting"]],
  ["u-mo","film:7",9,12,"",["the acting"]],
  ["u-cass","film:7",8,11,"That last shot. ||She walks him to the car and doesn't say it, and then she cries on the way back.||",["the ending"]],

  ["me","tv:1",10,30,"",["the writing","the acting"]],
  ["u-mo","tv:1",10,26,"Season four is the best television there is.",["the writing"]],
  ["u-rue","tv:1",9,22,"",["the writing"]],

  ["me","game:1",10,40,"The only game I'd call a masterpiece without flinching.",["the ending","the atmosphere"]],
  ["u-cass","game:1",9,35,"",["the atmosphere"]],
  ["me","game:2",8,52,"",["the writing"]],
  ["u-rue","game:2",10,48,"Twelve hours in a fictional country and I still miss it.",["the writing"]],

  ["me","book:2",9,64,"Four generations and it never once feels like homework.",["the writing"]],
  ["u-ali","book:2",10,60,"The best novel I've read in five years.",["the writing"]],
  ["u-ali","book:3",9,20,"",["the writing","the structure"]],
  ["me","book:1",7,90,"",["the atmosphere"]],

  ["me","film:8",9,18,"",["the look","the acting"]],
  ["u-mo","film:8",8,16,"",["the look"]],
  ["me","film:5",8,44,"Kingsley walks in and ruins everyone's holiday.",["the acting"]],
  ["u-mo","film:5",8,42,"",["the acting"]],
  ["me","tv:3",7,10,"",["the acting"]],
  ["u-cass","tv:3",8,9,"",["the acting"]],
  ["me","film:9",9,70,"Everything I've rated highly I tagged for the writing. This is why.",["the writing"]],
  ["u-mo","film:2",8,50,"",["the look"]],
  ["u-mo","film:3",7,33,"",["the look"]],
  ["u-cass","film:3",9,31,"LA has never looked like that before or since.",["the look"]],
  /* logged and nothing said: these fold into one line in the room */
  ["u-mo","tv:2",8,1,"",[]],
  ["u-mo","book:3",7,1,"",[]],
  ["u-mo","game:2",9,1,"",[]],
  ["u-ali","film:9",7,1.5,"",[]],
  /* the Halloween season: a few nights each, so the calendar and the room's race have life */
  ["me","film:31",9,18,"Not a jump scare in it and I didn't sleep.",["the acting"]],
  ["me","book:30",8,11,"",[]],
  ["me","film:32",8,4,"",["the look"]],
  /* one jord didn't get on with, and two friends who felt the same, so the suggestions
     have a low score to steer by and a shared one to point at */
  ["me","film:43",4,26,"Looked incredible. Couldn't tell you a single thing that happened.",[]],
  ["u-cass","film:43",3,33,"",[]],
  ["u-mo","film:43",5,58,"",[]],
  ["u-mo","film:30",10,20,"The blood test. Every time.",["the writing"]],
  ["u-mo","tv:30",9,13,"",[]],
  ["u-mo","film:31",8,8,"",[]],
  ["u-mo","book:30",8,5,"",[]],
  ["u-cass","film:32",9,15,"",["the look"]],
  ["u-cass","film:30",8,10,"",[]],
  ["u-ali","film:31",7,3,"",[]],
  /* the last two days, so People has rings across the top: rue and ali you follow,
     cass and mo you don't */
  ["u-rue","film:8",10,0.12,"The last shot. That's the review.",[]],
  ["u-ali","book:5",8,0.35,"Quietly devastating, then somehow hopeful.",[]],
  ["u-ali","film:7",9,0.9,"Two people not saying it for two hours.",["the acting"]],
  ["u-cass","game:1",9,0.55,"Go in knowing nothing.",[]],
  /* put down partway: a book you gave up on, and a film somebody walked out of */
  ["me","book:4",5,25,"Beautiful, and I was so tired.",[]],
];
/* where they stopped, and the lines people kept — both ride in an entry's context */
const CONTEXT = {
  "me|book:4":{ done:"Didn't finish", stopped:"p. 140" },
  "u-cass|film:6":{ done:"Walked out", stopped:"50 minutes in" },
  "me|film:1":{ line:"Don't let yourself get attached to anything you are not willing to walk out on in thirty seconds flat." },
  "u-ali|book:2":{ line:"History has failed us, but no matter." },
  "u-ali|film:9":{ line:"I'm not the guy you kill. I'm the guy you buy." },
};

/* how things felt, so the picker's "how do you want to feel" has people behind it */
const MOODED = { "film:1":["Tense","Exciting"], "film:2":["Tense","Thoughtful"], "film:3":["Tense","Exciting"], "film:4":["Thoughtful","Tense"],
  "film:5":["Funny","Tense"], "film:6":["Thoughtful","Strange","Sad"], "film:7":["Romantic","Sad","Hopeful"], "film:8":["Sad","Thoughtful"], "film:9":["Tense"],
  "tv:1":["Tense","Thoughtful"], "tv:2":["Strange","Sad"], "tv:3":["Funny","Tense"], "book:1":["Exciting","Strange"], "book:2":["Sad","Hopeful"], "book:3":["Thoughtful"],
  "game:1":["Strange","Hopeful"], "game:2":["Funny","Strange"], "film:30":["Scary","Tense"], "film:31":["Scary"], "film:32":["Scary","Strange"], "tv:30":["Scary","Sad"] };
/* where people saw it or got it, so "the best places" has something to rank */
const PLACES = { "u-ali|film:1":["cinema","The Lantern",5], "u-mo|film:1":["cinema","The Lantern",4], "u-cass|film:3":["cinema","Picturehouse on King St",4],
  "u-mo|film:7":["cinema","Picturehouse on King St",5], "u-mo|film:6":["cinema","The Lantern",5], "u-rue|film:8":["cinema","Odeon Central",3], "u-cass|film:8":["cinema","Odeon Central",2],
  "me|film:1":["cinema","The Lantern",5], "me|book:2":["bookshop","Night Owl Books",5],
  "u-ali|book:2":["bookshop","Night Owl Books",5], "u-mo|book:30":["bookshop","Night Owl Books",4], "u-mo|book:3":["library","Central Library",4], "u-ali|book:5":["library","Central Library",5] };
const withPlace = (u, w, c) => { const x = PLACES[u + "|" + w]; return x ? { ...(c || {}), venueKind:x[0], venue:x[1], venueRate:x[2], ...(x[0] === "cinema" ? { where:"At the cinema" } : {}) } : c; };
const withMoods = (u, w, c) => MOODED[w] && (u.length + w.length) % 3 !== 0 ? { ...(c || {}), moods:MOODED[w] } : (c || null);
const entries = LOG.map(([u,w,score,d,note,loved], i) => ({
  id:"e" + i, user_id:u, work_id:w, score, rated_on:day(d),
  note:note || null, loved:loved.length ? loved : null,
  breakdown:null, context:withPlace(u, w, withMoods(u, w, CONTEXT[u + "|" + w])), room_only:false, created_at:ago(d),
}));

/* The Wire, season one, so a show's page has episodes to open — and two of them have
   something said about them: one you've seen, one you haven't, which stays shut */
works["tv:1:s1"] = { id:"tv:1:s1", parent_id:"tv:1", kind:"tv", title:"Season 1", year:"2002", length:4, cover:works["tv:1"].cover, meta:{} };
[["The Target"],["The Detail"],["The Buys"],["Old Cases"]].forEach(([title], i) => {
  works[`tv:1:s1e${i + 1}`] = { id:`tv:1:s1e${i + 1}`, parent_id:"tv:1:s1", kind:"tv", title, year:"2002", length:59, meta:{} }; });
entries.push(
  { id:"ep1", user_id:"u-mo", work_id:"tv:1:s1e2", score:9, rated_on:day(9), note:"The chess scene. ||D'Angelo explaining the board to Bodie is the whole show in five minutes.||", loved:null, breakdown:null, context:null, room_only:false, part:true, created_at:ago(9) },
  { id:"ep2", user_id:"u-cass", work_id:"tv:1:s1e3", score:8, rated_on:day(6), note:"Did not see that ending coming. ||Wallace.||", loved:null, breakdown:null, context:null, room_only:false, part:true, created_at:ago(6) },
  { id:"ep3", user_id:"u-rue", work_id:"tv:1:s1e3", score:10, rated_on:day(5), note:"Best episode so far and it isn't close.", loved:null, breakdown:null, context:null, room_only:false, part:true, created_at:ago(5) });

const eid = (u,w) => entries.find(e => e.user_id === u && e.work_id === w)?.id;

/* the games run on the calendar, so the demo's are pinned to whenever it's opened:
   this week's prompt is half answered (you haven't), last week's is decided, and the
   month's bracket is one round in */
const ymd = d => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
const monday = back => { const d = new Date(); d.setHours(12, 0, 0, 0);
  d.setDate(d.getDate() - ((d.getDay() + 6) % 7) - back * 7); return ymd(d); };
const WK = monday(0), LASTWK = monday(1), MONTH = ymd(new Date()).slice(0, 7);
/* in January the awards still being shown are last year's */
const AWARD_YEAR = new Date().getMonth() === 0 ? new Date().getFullYear() - 1 : new Date().getFullYear();
const SEEDS = ["film:1","film:7","film:6","film:3","film:5","film:8","film:2","film:9"];
const answers = [
  ["u-mo",   WK, "film:8", "Watch it, then call your dad."],
  ["u-cass", WK, "film:7", "Twenty-four years in two hours and nobody raises their voice."],
  ["u-ali",  WK, "book:2", null],
  ["me",     LASTWK, "film:1", "The diner scene alone is worth the three hours."],
  ["u-mo",   LASTWK, "film:6", "You won't sleep, but you'll understand why."],
  ["u-rue",  LASTWK, "film:5", "Ben Kingsley as a weather system."],
  ["u-cass", LASTWK, "film:3", "Tom Cruise, grey hair, a taxi. Done."],
].map(([user_id, week, work_id, pitch]) => ({ room_id:"r1", week, user_id, work_id, pitch, created_at:ago(3) }));
const vote = (game, voter, choice, d = 2) => ({ room_id:"r1", game, voter, choice, created_at:ago(d) });
const roomVotes = [
  /* party rounds: Fake Blurb's vote is under way, and Who Rated It? is out */
  ...[["u-cass","real"],["u-mo","ra4"]].map(([v, c]) => vote("round:rr2", v, c, 0.5)),
  ...[["u-mo","u-ali"],["u-cass","u-rue"],["u-rue","u-ali"],["me","u-mo"]].map(([v, c]) => vote("round:rr3", v, c, 2)),
  ...[["me","u-rue"],["u-mo","me"],["u-rue","me"],["u-cass","u-mo"]].map(([v, c]) => vote("prompt:" + LASTWK, v, c, 4)),
  /* the quarter-finals; the pairs are seeds 1v8, 4v5, 2v7, 3v6 */
  ...[["me","film:1"],["u-mo","film:1"],["u-ali","film:9"],["u-cass","film:1"],["u-rue","film:1"]].map(([v, c]) => vote(`bracket:${MONTH}:1:0`, v, c, 6)),
  ...[["me","film:5"],["u-mo","film:3"],["u-ali","film:5"],["u-cass","film:3"],["u-rue","film:5"]].map(([v, c]) => vote(`bracket:${MONTH}:1:1`, v, c, 6)),
  ...[["me","film:7"],["u-mo","film:7"],["u-ali","film:2"],["u-cass","film:7"],["u-rue","film:2"]].map(([v, c]) => vote(`bracket:${MONTH}:1:2`, v, c, 6)),
  ...[["me","film:6"],["u-mo","film:6"],["u-ali","film:8"],["u-cass","film:8"],["u-rue","film:6"]].map(([v, c]) => vote(`bracket:${MONTH}:1:3`, v, c, 6)),
  /* the semis have started without you */
  vote(`bracket:${MONTH}:2:0`, "u-mo", "film:1", 1), vote(`bracket:${MONTH}:2:0`, "u-cass", "film:5", 1),
  vote(`bracket:${MONTH}:2:1`, "u-mo", "film:6", 1),
  /* mo has put Saturday to the room; two of you have voted */
  vote("night:n1", "u-mo", "film:4", 1), vote("night:n1", "u-cass", "film:2", 1),
  /* the room's awards (they open in December): two of you have already voted for film */
  vote(`awards:${AWARD_YEAR}:film`, "u-mo", "film:1", 1), vote(`awards:${AWARD_YEAR}:film`, "u-cass", "film:7", 1),
  /* and two of them are swiping for tonight: one match already, Slow Horses still open */
  ...[["u-mo","tv:3","y"],["u-mo","film:8","y"],["u-mo","film:5","y"],["u-cass","film:8","y"],["u-cass","tv:3","n"]].map(([v, w, c]) => vote(`swipe:${day(0)}:${w}`, v, c, 0.05)),
];

export function demoSeed() {
  return {
    profile:{ id:"me", handle:"jord", bio:"Four mediums, one shelf.", avatar:{ blob:"1-0", tbg:10 }, goals:{ "2026":{ total:20, film:10, book:4 } },
      created_at:ago(1180) },
    signedOut:false,
    /* heads-ups people have flagged on the scary ones */
    work_warnings:[["film:31","Death of a child",["u-ali","u-mo","u-cass"]],["film:31","Gore",["u-ali","u-rue"]],["film:31","Jump scares",["u-mo"]],
      ["film:32","Animal harm",["u-cass","u-rue"]],["film:30","Gore",["u-mo","u-ali","u-rue"]],["film:30","Animal harm",["u-mo","u-cass"]],["film:6","Death of a child",["u-rue"]]]
      .flatMap(([work_id, warning, who]) => who.map(user_id => ({ work_id, warning, user_id, created_at:ago(20) }))),
    profiles:PEOPLE.map(p => ({ avatar:null, ...p, created_at:ago(900) })),
    works,
    entries,
    seen:[{ user_id:"me", work_id:"tv:1:s1e1" }, { user_id:"me", work_id:"tv:1:s1e2" }],
    /* what people are partway through, so the room's "on now" strip has bars and a next episode */
    nows:[
      { user_id:"u-ali", work_id:"book:2", started_on:day(12), at:"p. 310 of 496", updated_at:ago(.012) },
      { user_id:"u-mo", work_id:"tv:2", started_on:day(5), at:"S2 E4", updated_at:ago(.5) },
      { user_id:"u-cass", work_id:"game:2", started_on:day(9), at:"40%", updated_at:ago(1) },
      /* yours, gone quiet: Up next asks whether you finished it */
      { user_id:"me", work_id:"tv:2", started_on:day(40), at:"S1 E6", updated_at:ago(26) },
    ],

    lists:[{ id:"L1", owner:"me", name:"the shelf", created_at:ago(400) }],
    list_items:["film:2","film:4","tv:2","book:3","game:2","film:20","game:20"]
      .map((work_id, i) => ({ list_id:"L1", work_id, added_at:ago(30 - i), position:null })),

    rooms:[{ id:"r1", name:"The Pit", code:"PIT42X", symbol:"disco", created_at:ago(300) }],
    room_members:[["me",300],["u-mo",298],["u-ali",240],["u-cass",120],["u-rue",90]]
      .map(([user_id, d]) => ({ room_id:"r1", user_id, joined_at:ago(d) })),

    clubs:[{ id:"c1", room_id:"r1", name:"Sunday Club", scope:"room",
      items:["film:1","film:2","film:3","film:4","film:5","film:6","film:7"],
      due:null, closed_at:null, created_by:"me", created_at:ago(60) }],
    club_members:[
      { club_id:"c1", user_id:"me",     joined_at:ago(60), started_at:ago(60), finished_at:null },
      { club_id:"c1", user_id:"u-mo",   joined_at:ago(59), started_at:ago(59), finished_at:null },
      { club_id:"c1", user_id:"u-cass", joined_at:ago(40), started_at:ago(40), finished_at:null },
    ],
    club_votes:[],

    reactions:[
      { entry_id:eid("me","film:1"),  user_id:"u-mo" },
      { entry_id:eid("me","film:1"),  user_id:"u-rue" },
      { entry_id:eid("me","film:6"),  user_id:"u-rue" },
      { entry_id:eid("u-rue","film:1"), user_id:"me" },
      { entry_id:eid("u-ali","book:2"), user_id:"me" },
      { entry_id:eid("u-juno","film:7"), user_id:"u-mo" }, { entry_id:eid("u-juno","film:7"), user_id:"u-rue" },
      { entry_id:eid("u-pip","book:2"), user_id:"u-ali" },
    ].filter(r => r.entry_id),
    replies:[
      { id:"r-1", entry_id:eid("me","film:6"), user_id:"u-cass",
        body:"Genuinely don't understand what you all hear in this.", created_at:ago(4) },
      { id:"r-2", entry_id:eid("me","film:6"), user_id:"me",
        body:"That's the point though — you're not supposed to be able to stop hearing it.", created_at:ago(3) },
      { id:"r-3", entry_id:eid("me","film:1"), user_id:"u-ali",
        body:"It is however still very long.", created_at:ago(2) },
    ].filter(r => r.entry_id),

    top_lists:[{ id:"t1", owner:"me", name:"all time", created_at:ago(200) },
      { id:"t2", owner:"u-mo", name:"rank:film", created_at:ago(40) },
      { id:"t3", owner:"u-cass", name:"rank:film", created_at:ago(30) }],
    top_list_items:[
      ...["tv:1","game:1","film:1","book:2","film:6"].map((work_id, i) => ({ top_list_id:"t1", work_id, rank:i + 1 })),
      ...["film:1","film:6","film:7","film:8","film:5","film:2","film:3"].map((work_id, i) => ({ top_list_id:"t2", work_id, rank:i + 1 })),
      ...["film:3","film:7","film:1","film:5","film:6"].map((work_id, i) => ({ top_list_id:"t3", work_id, rank:i + 1 })),
    ],

    room_answers:answers,
    room_votes:roomVotes,
    room_asks:[{ id:"a1", room_id:"r1", user_id:"u-cass", body:"Something short and tense for Friday? Under two hours.", closed:false, created_at:ago(1) }],
    room_ask_answers:[{ ask_id:"a1", user_id:"u-mo", work_id:"film:5", note:"89 minutes and Ben Kingsley never blinks.", created_at:ago(0.8) }],
    room_nights:[{ id:"n1", room_id:"r1", at:soon(2), options:["film:2","film:4","film:9"], created_by:"u-mo", created_at:ago(1) }],
    /* ali started a read-along of Pachinko: everyone's somewhere different, rue hasn't
       begun, and two of the notes are further on than you are */
    room_alongs:[{ id:"al1", room_id:"r1", work_id:"book:2", unit:"chapter", total:40, ends_on:soon(26), ended_at:null, created_by:"u-ali", created_at:ago(12) }],
    along_progress:[["u-ali",25,.01],["u-mo",14,.4],["me",11,1],["u-cass",9,2]]
      .map(([user_id, at, d]) => ({ along_id:"al1", user_id, at, updated_at:ago(d) })),
    along_notes:[
      { id:"aln1", along_id:"al1", user_id:"u-cass", at:4, body:"Sunja at the boarding house. Four chapters in and I'd already die for her.", created_at:ago(9) },
      { id:"aln2", along_id:"al1", user_id:"me", at:8, body:"Took me a few chapters to settle, but I'm in now.", created_at:ago(4) },
      { id:"aln3", along_id:"al1", user_id:"u-mo", at:10, body:"Can't decide if Hansu is the villain or the only one who sees clearly. ||Both?||", created_at:ago(2) },
      { id:"aln4", along_id:"al1", user_id:"u-mo", at:14, body:"I had to put it down and go for a walk after this one.", created_at:ago(.4) },
      { id:"aln5", along_id:"al1", user_id:"u-ali", at:22, body:"Nobody warned me about chapter 22. Come and find me when you get here.", created_at:ago(.05) },
    ],
    room_brackets:[{ room_id:"r1", month:MONTH, kind:"film", seeds:SEEDS, created_by:"u-mo", created_at:ago(20) }],

    /* lists people made: one open to the room, one ranked, one of yours */
    theme_lists:[
      { id:"tl1", owner:"u-mo", title:"Two hours or less, no notes", note:"For a weeknight. Add yours.", ranked:false, open:true, created_at:ago(40), updated_at:ago(2) },
      { id:"tl2", owner:"u-cass", title:"Cities at night", note:"Sodium light and somebody driving.", ranked:true, open:false, created_at:ago(30), updated_at:ago(6) },
      { id:"tl3", owner:"me", title:"The long ones worth it", note:"", ranked:false, open:false, created_at:ago(20), updated_at:ago(9) },
      { id:"tl4", owner:"u-ali", title:"Sunday Club: slow and strange", note:"One a week until the end of the month. Add what you'd put on.", ranked:false, open:true, due:soon(26), created_at:ago(12), updated_at:ago(1) },
      { id:"tl5", owner:"u-rue", title:"Games that feel like a film", note:"And the film they feel like.", ranked:true, open:false, created_at:ago(3), updated_at:ago(3) },
    ],
    theme_list_items:[
      ...["film:5","film:7","film:8","film:32","film:2"].map((work_id, i) => ({ list_id:"tl1", work_id, added_by:i === 4 ? "u-cass" : "u-mo", position:i, added_at:ago(40 - i) })),
      ...["film:3","film:1","film:43","film:40","tv:3"].map((work_id, i) => ({ list_id:"tl2", work_id, added_by:"u-cass", position:i, added_at:ago(30 - i) })),
      ...["film:1","tv:1","book:2","film:4"].map((work_id, i) => ({ list_id:"tl3", work_id, added_by:"me", position:i, added_at:ago(20 - i) })),
      ...["film:9","film:40","book:1","tv:2"].map((work_id, i) => ({ list_id:"tl4", work_id, added_by:i === 3 ? "u-mo" : "u-ali", position:i, added_at:ago(12 - i) })),
      ...["game:1","game:2","film:3"].map((work_id, i) => ({ list_id:"tl5", work_id, added_by:"u-rue", position:i, added_at:ago(3) })),
    ],
    /* the daily puzzle and a couple of party rounds, so Play has a game going */
    daily_scores:[["u-mo",0,2,true],["u-cass",0,4,true],["u-mo",1,1,true],["u-ali",1,3,true],["u-cass",2,0,false],["u-rue",1,5,true],["me",1,2,true],["u-mo",8,1,true],["u-mo",9,2,true]]
      .map(([user_id, back, clues, solved]) => ({ user_id, game:"clues", day:day(back), clues:clues || 6, solved, created_at:ago(back) })),
    room_rounds:[
      { id:"rr1", room_id:"r1", game:"pitch", payload:{ work:{ id:"film:1", kind:"film", title:"Heat", year:"1995", cover:"" } }, created_by:"u-cass", created_at:ago(0.2) },
      { id:"rr2", room_id:"r1", game:"blurb", payload:{ work:{ id:"film:5", kind:"film", title:"Sexy Beast", year:"2000", cover:"" }, real:"A retired safecracker's sunny Spanish exile is shattered when a terrifying old associate arrives to recruit him for one last job." }, created_by:"u-mo", created_at:ago(1.2) },
      { id:"rr3", room_id:"r1", game:"who", payload:{ entry:"x", work:"film:2", note:"Two hours of a man refusing to be told what to do, and I believed every minute of it.", score:9, _secret:"u-ali" }, created_by:"u-rue", created_at:ago(2.5) },
    ],
    round_answers:[
      { id:"ra1", round_id:"rr1", user_id:"u-mo", body:"Two middle-aged men really need to talk about their feelings. Three hours. Some traffic.", created_at:ago(0.15) },
      { id:"ra2", round_id:"rr1", user_id:"u-ali", body:"A man refuses to commit to anything for longer than 30 seconds, including this film.", created_at:ago(0.1) },
      { id:"ra3", round_id:"rr2", user_id:"u-cass", body:"An ageing pool cleaner discovers his villa's pool is a portal to 1970s London.", created_at:ago(1.1) },
      { id:"ra4", round_id:"rr2", user_id:"u-ali", body:"A British gangster opens a tapas bar, and the tapas bar fights back.", created_at:ago(1) },
      { id:"ra5", round_id:"rr2", user_id:"u-rue", body:"Two old friends sunbathe until one of them is a rock.", created_at:ago(0.9) },
    ],
    theme_list_likes:[{ list_id:"tl1", user_id:"u-cass" }, { list_id:"tl1", user_id:"u-rue" }, { list_id:"tl2", user_id:"me" }, { list_id:"tl3", user_id:"u-mo" }],
    /* where a few of Up next's things stream, for the services filter; Thief has just
       arrived on Netflix (it wasn't anywhere the last time the app looked) */
    services:["netflix","stan"],
    providers:{ "film:2":["Netflix"], "film:4":["Stan","Prime Video"], "tv:2":["Max"], "film:9":["Netflix"], "film:1":["Prime Video"], "tv:30":["Netflix"], "film:3":["Stan"] },
    providersBefore:{ "film:2":[], "film:4":["Stan","Prime Video"], "tv:2":["Max"] },

    follows:[{ follower:"me", followee:"u-rue" }, { follower:"me", followee:"u-ali" },
      { follower:"u-mo", followee:"me" }, { follower:"u-cass", followee:"me" }],
  };
}
