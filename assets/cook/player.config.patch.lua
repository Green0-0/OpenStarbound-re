-- cook (C1): the old cooking recipes are gone (doc/cooking-overhaul/content.md, section C1).
-- Drops every default blueprint whose output is a removed food/drink or brewing intermediate (by name, so it
-- does not depend on array indices that FU and other patches shift), and makes the generic kitchen ingredients
-- that stay craftable at campfire-tier stations always known (rebalance.md R9).
local removedList = {
  "16gbpasty", "2kbpotage", "8gbpizzap", "acutaque", "aetherdonut", "agedrum", "alemash", "alienfruitjam",
  "alienfruitjuice", "amberrum", "ambrosia", "americancoffee", "apegrapes", "apejuice", "apexfritter",
  "applecider", "applecinnamonpie", "applecrumble", "applehoneystraw", "applejuice", "applemash",
  "appleschnapps", "automatoshake", "automatostew", "avesmingoicecream", "avesmingojuice", "avikanmeal",
  "awfuloffalsmoothie", "babyheadonastick", "baconpancakes", "bananacon", "bananacreamdonut",
  "bananacreampie", "bananaicecream", "bananamilk", "bananapudding", "bananaschnapps", "bananasplit",
  "batteredbanana", "beakseedbread", "beakseedjam", "beakseedtart", "beer", "berrymeat", "bigbreakfast",
  "blam", "blisterwhiskey", "bloodbrandy", "bloodyboogerbread", "bloodycorpsewaffles", "bloodypuss",
  "bluecheese", "bolbohnjam", "boltos", "bonbonbonbons", "bonbons", "boogerbread", "bowelchocolate",
  "bowlofbrains", "bread", "brineapple", "burningeyeballs", "butteronastick", "cactiicecream", "cactusjuice",
  "cake", "cakevegan", "campfirebanana", "candiedcorn", "candyapple", "candyautomato", "cannedfood",
  "caramelsoggypaper", "carrotbread", "carrotcake", "carrotcakevegan", "carrotjuice", "carrotsoup",
  "champagne", "cheeseburger", "cherrycrumble", "cherryjam", "cherryjuice", "cherrymash", "cherrypie",
  "cherryporridge", "cherryschnapps", "chewablemagnet", "chickenjuice", "chocodonut", "chocolatecake",
  "chocolatecakevegan", "chocolateyumyum", "choconut", "chunkymeatcoffee", "cinnamonchallenge",
  "cinnamonoatmeal", "cinnamonroll", "cinnamonschnapps", "cinnamonsugarcups", "cinnamonswirlbread",
  "coconuticecream", "coconutmilk", "coconutrice", "codezerches", "coffee", "coffeecake", "coffeecakevegan",
  "coldmarrowpanini", "coralcreepcurry", "corncob", "cornpeckers", "corpsecandy", "corvexdrink",
  "crunchychickpie", "crystalcola", "cthushi", "cyanider", "darkale", "darkalemash", "darkbeer", "darkmalt",
  "darkrum", "darkwort", "deathvodka", "desertsalsa", "duncecookie", "dunebun", "eggshooticecream",
  "eggshootsalad", "elderbeer", "eldercookie", "eldurkey", "erchiusomlette", "espresso", "esteemedvintage",
  "eyebowls", "feathercrownjam", "featherfood", "fierycandy", "filteredcoffee", "fishdumplings",
  "fishfingers", "fishinabone", "fishnchips", "fishpie", "fishstew", "flatwhite", "fleshcookie",
  "fluffyruffs", "fruitsalad", "fualgaemeal", "fuapplehoneypie", "fuavikanspices", "fubloodchalice",
  "fuburger", "fucake", "fucake2", "fuchocolatebar", "fuchocolatechipcookie", "fuchocolatechipcookie2",
  "fuchurros", "fuerithianalgaemeal", "fulemonlobster", "fulobsterbisque", "fupeachpie", "fupearpie",
  "fupinacolada", "fusoggypaper", "fusushi", "gardensalad", "garflipp", "glowburger",
  "gnomeandveggiesandwich", "goldmead", "gorgecake", "grainwater", "grapehoneystraw", "grapejuice",
  "grapemash", "grapeschnapps", "greggnog", "grilledsneeze", "gutstoppers", "gygaxjuice", "hamburger",
  "hobbyglue", "honeybread", "honeyham", "honeynutboltos", "honeystraw", "horchata", "horkulsausage",
  "hotbone", "hothothotpot", "humaneyeball", "icecookie", "iceglobespirit", "ictea", "idiotsandwich",
  "irradiumroll", "kadavancactusjuice", "kadavanmeatjuice", "kahla", "kahla2", "kilvratjug", "kiwijam",
  "kiwijuice", "lager", "lambic", "latte", "lavawhiskey", "leadandjsandwich", "licecream", "lightale",
  "luckydip", "magicallunch", "magmacookie", "malt", "marrowsoup", "mashedpotato", "meadbottle",
  "meatdumplings", "meatpickle", "meatpie", "meatsmoothie", "meatstew", "meatwine", "minthumbug",
  "miracleambrosia", "mocha", "murdermeatmysterybox", "mushroombread", "mushroomquiche", "mushroomrice",
  "neonhoneystraw", "neonmelonjam", "nightmarefuel", "nutsandbolts", "oceanrisotto", "oceansalsa",
  "oceansurprise", "ocularoobleck", "oculemonade", "oculemonmeringue", "oculemonstew", "oilstew", "omelette",
  "orangehoneystraw", "orphanpaste", "pancakes", "pasty", "peachjuice", "peachmash", "peachschnapps",
  "pearjuice", "pearlpeabroth", "pearlpeajam", "pearlpeapancakes", "pearlpeaparcels", "pearlpearisotto",
  "pearmash", "perry", "perrybottle", "phaseshake", "pineapplejam", "pineapplejuice", "pineapplepizzaslice",
  "piodia", "pitchblack", "pizzaslice", "plaguepestpancakes", "plasmangoicecream", "plutoniumcookie",
  "porridge", "poutine", "pozest", "premiumcyanider", "protopancakes", "protovex", "pukacolaquantum",
  "pussplumjam", "pussplumpudding", "pussplumtart", "putridpestpuree", "pyreitecurry", "quichelorraine",
  "radienbeer", "redsnow", "reefcola", "reefjuice", "reefpodsurprise", "reefshake", "relish", "ricecake",
  "ricepudding", "ricewine", "roastdinner", "rustchowder", "rustmead", "saltsalad", "scumslim",
  "seafoodgratin", "sentientcookie", "severedear", "severedheadplatter", "sewerfrieswithbacon",
  "shadowspirits", "slamrockshake", "sludgecone", "smallcrayonbox", "smash", "snowcone", "soakedwheat",
  "soda", "soggysack", "solariumbiscuit", "solariumcookie", "solstew", "solusjam", "soulleafspritz",
  "sourmilkandbees", "specialrice", "spicebol", "spicyfeathercrown", "spicyribs", "spidercotton",
  "spikycookies", "spirits", "spookydonut", "spookypie", "stickyribs", "stout", "stuffedautomato",
  "stuffeddirturchin", "stuffeddunebun", "stuffedtomato", "sushi", "sweetmeat", "sweetpopcorn", "sweetpunch",
  "tearnutbutter", "tearnutbuttercookie", "tearnutbuttersandwich", "thelusianwine", "thornjuice",
  "timewinderschnapps", "tofu", "tomatojuice", "tomatosoup", "toxicjamdonut", "toxicjuice", "toxicsludge",
  "toxictart", "toxictopjam", "tropicalpunch", "uberdinner", "ultimatejuice", "uraniumcookie",
  "violirootplate", "volcanicsalsa", "vxspecialblend", "wartweedjam", "wartweedjamdonut", "wartweedsalad",
  "wartweedstew", "wartwine", "weyene", "wheatsprout", "whiterum", "winebottle", "wort", "yeastwater",
  "yettas",
}
local removed = {}
for _, n in ipairs(removedList) do removed[n] = true end

local alwaysKnown = { "cheese", "fubutter", "chocolate", "caramel" }

local function itemName(entry)
  if type(entry) == "table" then return entry.item or entry.name end
  return entry
end

function patch(config, path)
  local blueprints = config.defaultBlueprints
  if type(blueprints) ~= "table" then return config end
  for _, list in pairs(blueprints) do
    if type(list) == "table" then
      for i = #list, 1, -1 do
        if removed[itemName(list[i])] then table.remove(list, i) end
      end
    end
  end
  local tier1 = blueprints.tier1
  if type(tier1) == "table" then
    local known = {}
    for _, e in ipairs(tier1) do known[itemName(e)] = true end
    for _, n in ipairs(alwaysKnown) do
      if not known[n] then table.insert(tier1, { item = n }) end
    end
  end
  return config
end
