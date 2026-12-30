-- EQ Plat Overlay guide data, converted from EQ Plat Overlay v2.
-- Edit these freely. Aimed at a server in the Omens of War to Prophecy of Ro era.
-- SPDX-License-Identifier: GPL-3.0-or-later

local Guide = {}

-- Player notes are shown as "Forum: ..." unless the line starts with "Allakhazam:".
Guide.Spots = {
    {
        name = "Steamfont Mountains", min = 20, max = 30, style = "Solo",
        zones = { "steamfont", },
        tip = "Kill brownies. Keep saltpeter, iron oxide and brownie parts for crafters.",
        note = "",
    },
    {
        name = "Upper Guk spiders", min = 20, max = 30, style = "Solo",
        zones = { "city of guk", "upper guk", },
        tip = "Spiders drop plenty of silk. Sell it to tailors, not a merchant.",
        note = "Suggested for silk on progression servers.",
    },
    {
        name = "Permafrost goblins", min = 20, max = 30, style = "Solo",
        zones = { "permafrost", },
        tip = "Goblins with vendor loot. Bring weight-reducing bags and skip the cheapest drops.",
        note = "A few hundred plat every couple of hours at 21 to 26.",
    },
    {
        name = "Southern Karana", min = 20, max = 30, style = "Solo",
        zones = { "southern plains of karana", "south karana", "splitpaw", },
        tip = "Aviaks for gems that jewelers buy. The gnolls at Splitpaw drop gems and fine steel.",
        note = "Allakhazam: One gnoll haul came to about 150 plat.",
    },
    {
        name = "Rallic Packs", min = 20, max = 35, style = "Craft",
        zones = { "hollowshade", "shadeweaver", },
        tip = "Owlbear pelts from Hollowshade plus shadeling silk from Shadeweaver's. Sell the mats or sew the packs.",
        note = "",
    },
    {
        name = "Eastern Karana", min = 20, max = 40, style = "Solo",
        zones = { "eastern plains of karana", "east karana", },
        tip = "Spiders for vendor loot, cats for pelts. Later, giants, cyclops and griffon feathers.",
        note = "",
    },
    {
        name = "Shadeweaver skeletons", min = 20, max = 40, style = "Solo",
        zones = { "shadeweaver", },
        tip = "Skeletons can drop swirling shadows. Check that buyers still want them before you start.",
        note = "Allakhazam: About 1k an hour, selling at 35 to 50 plat each.",
    },
    {
        name = "High Keep guards", min = 25, max = 35, style = "Solo",
        zones = { "high keep", "highkeep", },
        tip = "Fine steel swords to vendor. Killing guards costs faction, so think before using your main.",
        note = "About 5 plat a kill, with XP at 25 to 30.",
    },
    {
        name = "Frontier Mountains giant fort", min = 26, max = 36, style = "Solo",
        zones = { "frontier mountains", },
        tip = "Giants drop coin and heavy weapons worth selling. Safer with a partner.",
        note = "Allakhazam: Common weapons sold to merchants for 12 to 35 plat.",
    },
    {
        name = "Runnyeye", min = 30, max = 40, style = "Solo",
        zones = { "runnyeye", },
        tip = "Goblins with plenty of vendor loot. Sneak lets you sell inside the zone.",
        note = "",
    },
    {
        name = "Solusek's Eye", min = 30, max = 40, style = "Solo",
        zones = { "solusek's eye", "solusek`s eye", },
        tip = "Coin on most mobs, fine steel weapons and lots of named.",
        note = "Called very profitable. Mobs carry up to 2 plat each.",
    },
    {
        name = "Everfrost giants", min = 30, max = 45, style = "Solo",
        zones = { "everfrost", },
        tip = "Giants outside Permafrost. Coin like hill giants, but few spawns.",
        note = "Allakhazam: About 50 plat a kill for a level 35 druid.",
    },
    {
        name = "Crystal Caverns geonids", min = 30, max = 45, style = "Solo",
        zones = { "crystal caverns", },
        tip = "Geonids for coin and gems. Keep the velium for smiths. There is a bank at the bottom of the zone.",
        note = "Allakhazam: Almost 1k an hour in 2007.",
    },
    {
        name = "Lavastorm basilisks", min = 30, max = 50, style = "Solo",
        zones = { "lavastorm", },
        tip = "Saltpeter and basilisk eggs. The stun is rough on melee.",
        note = "",
    },
    {
        name = "Ocean of Tears cyclops", min = 34, max = 70, style = "Solo",
        zones = { "ocean of tears", },
        tip = "Seafury island. Coin plus gems you can sell to players.",
        note = "Gornit, the island's hill giant, was one player's top pick from 34.",
    },
    {
        name = "Marus Seru rockhoppers", min = 35, max = 50, style = "Solo",
        zones = { "marus seru", },
        tip = "Rockhopper hides for tailors. Usually quiet.",
        note = "",
    },
    {
        name = "Rathe hill giants", min = 35, max = 70, style = "Solo",
        zones = { "rathe mountains", },
        tip = "The classic raw coin camp: easy, but often contested. Killing nearby mobs can speed up giant spawns.",
        note = "Reports from 1k to 10k an hour. Several players call 10k unrealistic.\nAllakhazam: 1,100 plat in 2 hours at level 49, but another player got under 100 from 20 giants.",
    },
    {
        name = "Gulf of Gunthak", min = 45, max = 55, style = "Solo",
        zones = { "gunthak", },
        tip = "Most kills drop a weapon to vendor, with no faction loss. Leave the fort to groups.",
        note = "Allakhazam: Weapons sell for 3 to 5 plat each.",
    },
    {
        name = "Mines of Nurga", min = 45, max = 55, style = "Solo",
        zones = { "mines of nurga", },
        tip = "Goblins for coin, plus goblin skins and mineral salt to sell to players. Usually quiet.",
        note = "Allakhazam: About 150 plat an hour before selling the salt and skins.",
    },
    {
        name = "Dulak's Harbor", min = 48, max = 60, style = "Solo",
        zones = { "dulak", },
        tip = "Pirates carry coin and weapons, with a gem now and then. Camp the boats and skip the caves. Save Iksar blood.",
        note = "Allakhazam: 4 to 9 plat a mob. One player made 6k in an hour in 2003, but gem drops were cut later.",
    },
    {
        name = "Kael / Velketor's", min = 50, max = 60, style = "Group",
        zones = { "kael drakkel", "velketor", },
        tip = "Dungeon crawls for groups or well-geared soloers. Time a run before you commit.",
        note = "",
    },
    {
        name = "Chardok kennels", min = 50, max = 60, style = "Group",
        zones = { "chardok", },
        tip = "Lower Chardok around the kennels. Good XP while you loot.",
        note = "Named on the official forum as the best zone for cash drops.",
    },
    {
        name = "Temple of Droga", min = 50, max = 60, style = "Group",
        zones = { "temple of droga", },
        tip = "Everything but the spiders drops coin. In the low 50s, start at the back near Nurga.",
        note = "Allakhazam: Up to 24 plat from one mob.",
    },
    {
        name = "Crypt of Nadox", min = 50, max = 65, style = "Solo",
        zones = { "nadox", },
        tip = "Work the undead side and pull one at a time. Some mobs strip your buffs.",
        note = "Allakhazam: About 2 to 9 plat a kill.",
    },
    {
        name = "The Hole", min = 50, max = 70, style = "Group",
        zones = { "the hole", "ruins of old paineel", },
        tip = "Undead and elementals. Quiet, with tradeable caster and priest gear.",
        note = "Picked for coin and XP at 60, and for its gem drops.",
    },
    {
        name = "City of Mist", min = 50, max = 70, style = "Group",
        zones = { "city of mist", },
        tip = "Dense mobs with raw coin. A hard solo at 50.",
        note = "Allakhazam: The bridge near the zone line can be soloed. One player did it at 52.",
    },
    {
        name = "Old Sebilis", min = 50, max = 70, style = "Group",
        zones = { "sebilis", },
        tip = "Better money than City of Mist, and harder. Bring a group.",
        note = "",
    },
    {
        name = "Acrylia Caverns", min = 50, max = 70, style = "Group",
        zones = { "acrylia", },
        tip = "Dungeon crawl. The Bloodpriest drops two acrylia swords, but both are lore, so carry one of each.",
        note = "About 10k in one to two hours at 70, two-boxed, plus Bazaar time.",
    },
    {
        name = "Plane of Justice", min = 60, max = 70, style = "Solo",
        zones = { "plane of justice", },
        tip = "Diamonds and vendor loot deeper in. With the Forage skill, planar fruit sells to bakers.",
        note = "Allakhazam: Players disagree. One liked it for diamonds and 40 plat vendor loot, another found little near the entrance.",
    },
    {
        name = "Plane of Innovation", min = 60, max = 70, style = "Solo",
        zones = { "plane of innovation", },
        tip = "Tinkering parts drop often. Foragers can also find clockwork grease.",
        note = "",
    },
    {
        name = "Plane of Valor", min = 60, max = 70, style = "Group",
        zones = { "plane of valor", },
        tip = "Hero parts sell most reliably. Valorium bricks move slowly.",
        note = "",
    },
    {
        name = "Bastion of Thunder", min = 60, max = 70, style = "Group",
        zones = { "bastion of thunder", "torden", },
        tip = "Jord and mephit meat for bakers. Named can drop ornate armor patterns.",
        note = "",
    },
    {
        name = "Plane of Nightmare", min = 60, max = 70, style = "Group",
        zones = { "plane of nightmare", },
        tip = "Hobgoblin cave for diamonds, nightmare iron and craft mats. The mats are slow to sell.",
        note = "Recommended from 65 for the hobgoblins' diamonds.",
    },
    {
        name = "Drunder, Fortress of Zek", min = 60, max = 70, style = "Group",
        zones = { "drunder", },
        tip = "Tradeskill materials used in higher-end combines.",
        note = "",
    },
    {
        name = "Grimling Forest hall", min = 60, max = 70, style = "Group",
        zones = { "grimling forest", },
        tip = "Clear the main hall. It pairs well with an Acrylia Caverns run.",
        note = "1k to 2k an hour at 70, two-boxed.",
    },
    {
        name = "Crypt of Decay", min = 65, max = 70, style = "Group",
        zones = { "crypt of decay", "lxanvom", },
        tip = "Diamonds and other gems, which hold value even at a merchant.",
        note = "Picked in two threads, one of them for its diamonds.",
    },
    {
        name = "Plane of Fire", min = 65, max = 70, style = "Group",
        zones = { "plane of fire", "doomfire", },
        tip = "Lots of gems, plus molten ore for tinkers. You need Elemental Planes access.",
        note = "Called easy, with a lot of gem drops.",
    },
    {
        name = "Dranik's Scar / Bloodfields", min = 65, max = 70, style = "Group",
        zones = { "dranik's scar", "dranik`s scar", "bloodfields", },
        tip = "Diamonds and some rare craft drops. Watch for rare augments too.",
        note = "Rated fair for diamonds.",
    },
    {
        name = "Nobles' Causeway", min = 65, max = 70, style = "Group",
        zones = { "nobles' causeway", "nobles` causeway", "noble's causeway", },
        tip = "Muramite runes, plus dragorn that can drop diamonds, blue diamonds and black sapphires.",
        note = "Allakhazam: Gems come from its drop list. Players report the runes.",
    },
    {
        name = "Sebilis Spore King", min = 68, max = 70, style = "Solo",
        zones = { "sebilis", },
        tip = "30 minute respawn with two bodyguards, often a placeholder. Drops the fungus tunic and staff.",
        note = "Said to top 10k an hour in 2005. Check tunic prices first.",
    },
    {
        name = "Cazic Thule sewers", min = 68, max = 70, style = "Solo",
        zones = { "cazic", },
        tip = "Rare spell components near the swirling red mass. Hold the first five rooms.",
        note = "One component about every 4 hours, for a cleric.",
    },
    {
        name = "Wall of Slaughter", min = 68, max = 70, style = "Group",
        zones = { "wall of slaughter", },
        tip = "Several camps in one zone. The southern wall is easier for weaker groups.",
        note = "On an official forum list for around 70.",
    },
    {
        name = "Ruined City of Dranik", min = 68, max = 70, style = "Group",
        zones = { "city of dranik", },
        tip = "Vendor loot, with less competition than Wall of Slaughter.",
        note = "A 2005 favorite for group farming.",
    },
    {
        name = "Creator missions", min = 68, max = 70, style = "Group",
        zones = { },
        tip = "Dragons of Norrath group missions. Sell the crystals you earn to players.",
        note = "40 crystals a run, about 200 plat each in 2005.",
    },
}

Guide.Sell = {
    {
        title = "Sell to players",
        items = {
            "Cultural ore, pelts and silk. Almost any mob can drop them.",
            "Muramite runes and tradeable gear from Omens of War named.",
            "Ornate armor patterns. Silk and leather helm or boots are worth far less.",
            "Hero parts, tinkering parts and baking meats from the Planes.",
            "Gems, if buyers beat the merchant price.",
            "Stacks of craft junk a merchant buys for copper. Forum players sell these through /barter.",
        },
    },
    {
        title = "Before you price it",
        items = {
            "Search the item in /bazaar and look at several sellers.",
            "Demand shifts weekly, so check again before a long farm.",
            "Check /barter for buyers. Alt+Shift+left-click an item to search for it.",
        },
    },
    {
        title = "Sell to a merchant",
        items = {
            "Anything that has sat on your trader for a week.",
            "Heavy, low-value loot. Do it before your bags fill up.",
        },
    },
}

Guide.Routine = {
    { name = "Watch for a Resource Hunter bonus", tip = "Zone bonuses reroll at midnight Pacific. Entering a boosted zone shows a hint. Coin and loot are the ones to chase.", },
    { name = "Check /bazaar and /barter prices", tip = "Pick today's target from what is selling.", },
    { name = "Empty your bags", tip = "Every free slot is loot you can carry back.", },
    { name = "Farm one spot for 30 minutes", tip = "Press Reset on Track first, for a clean number.", },
    { name = "Try a second spot and compare", tip = "Track lists plat per hour for each zone.", },
    { name = "Vendor the junk", tip = "Merchant sales count toward your rate.", },
    { name = "Put the good drops on your trader", tip = "Leave it up while you are away.", },
}

-- Official Fangbreaker schedule.
Guide.Unlocks = {
    { year = 2027, month = 2, day = 4, name = "The Serpent's Spine", },
    { year = 2027, month = 4, day = 29, name = "The Buried Sea", },
    { year = 2027, month = 6, day = 24, name = "Secrets of Faydwer", },
    { year = 2027, month = 9, day = 16, name = "Seeds of Destruction", },
    { year = 2027, month = 12, day = 9, name = "Underfoot", },
}

Guide.Goals = { 500, 1000, 2500, 5000, 10000, 25000, 50000, 100000, 250000, 500000, 1000000, }

return Guide
