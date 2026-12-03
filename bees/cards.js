/* Bee Kingdom card data, shared by the game (index.html) and the card gallery.
   Data only: no drawing (that's art.js) and no rules (that's rules.js).

   Fields set to null are the numbers that come from photos of the original cards, matched by
   card number: a meadow's points, claim track length and power, and each mission's bonus.
   Everything else here is our own theme: names, flavor text, colors and shapes for the art. */
(function (root) {
'use strict';

// res: N = Nectar, P = Pollen. track: "dance" (Waggle Dance) or "buzz".
// painting: the card's painted art (made with Canva, kept in bees/art/meadows/), relative to bees/.
// shape and colors drive the older drawn-in-code art in art.js.
const MEADOWS = [
 // ---- Nectar meadows ----
 {num:1, name:"Clover Patch", latin:"Trifolium repens", painting:"art/meadows/01-clover-patch.jpg", res:"N", track:"buzz", shape:"clover", colors:{pc:"#f4eef6",pc2:"#e2a9c6"}, points:null, trackLen:null, power:null, flavor:"Small, sweet and everywhere. The first stop for any young bee."},
 {num:2, name:"Lavender Rows", latin:"Lavandula angustifolia", painting:"art/meadows/02-lavender-rows.jpg", res:"N", track:"dance", shape:"lavender", colors:{pc:"#7d5bc4"}, points:null, trackLen:null, power:null, flavor:"Planted in long straight lines, like it was waiting for you."},
 {num:3, name:"Honeysuckle Hedge", latin:"Lonicera periclymenum", painting:"art/meadows/03-honeysuckle-hedge.jpg", res:"N", track:"dance", shape:"honeysuckle", colors:{pc:"#f7e3a0",pc2:"#f2b23e"}, points:null, trackLen:null, power:null, flavor:"The name says honey right there in it."},
 {num:4, name:"Foxglove Glen", latin:"Digitalis purpurea", painting:"art/meadows/04-foxglove-glen.jpg", res:"N", track:"buzz", shape:"foxglove", colors:{pc:"#d777b0"}, points:null, trackLen:null, power:null, flavor:"Crawl all the way in. The best sip is at the back."},
 {num:5, name:"Apple Orchard", latin:"Malus domestica", painting:"art/meadows/05-apple-orchard.jpg", res:"N", track:"dance", shape:"blossom", colors:{pc:"#fbe4ec",cc:"#e9c84a"}, points:null, trackLen:null, power:null, flavor:"No blossoms, no apples. The farmer knows who to thank."},
 {num:6, name:"Linden Lane", latin:"Tilia cordata", painting:"art/meadows/06-linden-lane.jpg", res:"N", track:"buzz", shape:"linden", colors:{pc:"#ecec9a"}, points:null, trackLen:null, power:null, flavor:"On a June evening the whole street hums."},
 {num:7, name:"Thistle Hill", latin:"Cirsium vulgare", painting:"art/meadows/07-thistle-hill.jpg", res:"N", track:"dance", shape:"thistle", colors:{pc:"#a55fc8"}, points:null, trackLen:null, power:null, flavor:"Prickly on the outside. Generous on the inside."},
 {num:8, name:"Bluebell Wood", latin:"Hyacinthoides non-scripta", painting:"art/meadows/08-bluebell-wood.jpg", res:"N", track:"buzz", shape:"bluebell", colors:{pc:"#5873d6"}, points:null, trackLen:null, power:null, flavor:"A blue carpet under the trees, but only for a few weeks."},
 {num:9, name:"Cherry Blossom Grove", latin:"Prunus serrulata", painting:"art/meadows/09-cherry-blossom-grove.jpg", res:"N", track:"dance", shape:"blossom", colors:{pc:"#f6b3cb",cc:"#c94d78"}, points:null, trackLen:null, power:null, flavor:"Pink petals fall like snow. The bees don't mind."},
 {num:10, name:"Borage Bed", latin:"Borago officinalis", painting:"art/meadows/10-borage-bed.jpg", res:"N", track:"buzz", shape:"star5", colors:{pc:"#4d7fe0",cc:"#2e2f4a",n:5,heads:3}, points:null, trackLen:null, power:null, flavor:"Refills its nectar every few minutes. Come back often."},
 {num:11, name:"Heather Moor", latin:"Calluna vulgaris", painting:"art/meadows/11-heather-moor.jpg", res:"N", track:"dance", shape:"heather", colors:{pc:"#b77cc4"}, points:null, trackLen:null, power:null, flavor:"Windy, wide and purple as far as you can fly."},
 {num:12, name:"Orange Grove", latin:"Citrus sinensis", painting:"art/meadows/12-orange-grove.jpg", res:"N", track:"buzz", shape:"blossom", colors:{pc:"#ffffff",cc:"#f2b81c",point:1}, points:null, trackLen:null, power:null, flavor:"Smells so sweet you can find it with your eyes closed."},
 {num:13, name:"Lilac Bush", latin:"Syringa vulgaris", painting:"art/meadows/13-lilac-bush.jpg", res:"N", track:"dance", shape:"lilac", colors:{pc:"#c08ad8"}, points:null, trackLen:null, power:null, flavor:"Follow the scent across three gardens. It's worth it."},
 {num:14, name:"Lily of the Valley", latin:"Convallaria majalis", painting:"art/meadows/14-lily-of-the-valley.jpg", res:"N", track:"buzz", shape:"lily", colors:{pc:"#ffffff"}, points:null, trackLen:null, power:null, flavor:"Tiny white bells hiding under big green leaves."},
 {num:15, name:"Rhododendron Walk", latin:"Rhododendron ponticum", painting:"art/meadows/15-rhododendron-walk.jpg", res:"N", track:"dance", shape:"rhodo", colors:{pc:"#ec5fa8"}, points:null, trackLen:null, power:null, flavor:"Great pink domes, each one a hundred flowers."},
 {num:16, name:"Rosemary Hedge", latin:"Salvia rosmarinus", painting:"art/meadows/16-rosemary-hedge.jpg", res:"N", track:"buzz", shape:"rosemary", colors:{pc:"#8fa6e6"}, points:null, trackLen:null, power:null, flavor:"Brush past it and the whole path smells of supper."},
 {num:17, name:"Mint Corner", latin:"Mentha spicata", painting:"art/meadows/17-mint-corner.jpg", res:"N", track:"dance", shape:"mint", colors:{pc:"#ffffff"}, points:null, trackLen:null, power:null, flavor:"It spreads everywhere. Nobody's complaining."},
 {num:18, name:"Bee Balm Border", latin:"Monarda didyma", painting:"art/meadows/18-bee-balm-border.jpg", res:"N", track:"buzz", shape:"beebalm", colors:{pc:"#e2412e"}, points:null, trackLen:null, power:null, flavor:"It's named after us. We take that personally."},
 {num:19, name:"Thyme Rockery", latin:"Thymus serpyllum", painting:"art/meadows/19-thyme-rockery.jpg", res:"N", track:"dance", shape:"thyme", colors:{pc:"#c99ad6"}, points:null, trackLen:null, power:null, flavor:"Low and tiny, tucked between warm stones."},
 {num:20, name:"Sage Garden", latin:"Salvia officinalis", painting:"art/meadows/20-sage-garden.jpg", res:"N", track:"buzz", shape:"sage", colors:{pc:"#6f6ad0"}, points:null, trackLen:null, power:null, flavor:"The cook grows it for the soup. The bees grow fat on it."},
 // ---- Pollen meadows ----
 {num:21, name:"Sunflower Field", latin:"Helianthus annuus", painting:"art/meadows/21-sunflower-field.jpg", res:"P", track:"dance", shape:"sunflower", colors:{pc:"#f8c51c",cc:"#5a3415"}, points:null, trackLen:null, power:null, flavor:"Every face turns to the sun. Every bee turns to the sunflowers."},
 {num:22, name:"Poppy Meadow", latin:"Papaver rhoeas", painting:"art/meadows/22-poppy-meadow.jpg", res:"P", track:"buzz", shape:"poppy", colors:{pc:"#e3362a"}, points:null, trackLen:null, power:null, flavor:"No nectar at all. Just mountains of dark pollen."},
 {num:23, name:"Dandelion Lawn", latin:"Taraxacum officinale", painting:"art/meadows/23-dandelion-lawn.jpg", res:"P", track:"dance", shape:"dandelion", colors:{pc:"#f6cf1c"}, points:null, trackLen:null, power:null, flavor:"Someone wants to mow it. Please don't."},
 {num:24, name:"Wild Rose Bramble", latin:"Rosa canina", painting:"art/meadows/24-wild-rose-bramble.jpg", res:"P", track:"buzz", shape:"rose", colors:{pc:"#f39cba",cc:"#f2c94a"}, points:null, trackLen:null, power:null, flavor:"Watch the thorns on the way in."},
 {num:25, name:"Crocus Hollow", latin:"Crocus vernus", painting:"art/meadows/25-crocus-hollow.jpg", res:"P", track:"dance", shape:"crocus", colors:{pc:"#9566d6",cc:"#f29a1c"}, points:null, trackLen:null, power:null, flavor:"Pokes up through the last snow. The first meal of spring."},
 {num:26, name:"Goldenrod Ditch", latin:"Solidago canadensis", painting:"art/meadows/26-goldenrod-ditch.jpg", res:"P", track:"buzz", shape:"goldenrod", colors:{pc:"#e9c01e"}, points:null, trackLen:null, power:null, flavor:"Lines every back road in September."},
 {num:27, name:"Cosmos Garden", latin:"Cosmos bipinnatus", painting:"art/meadows/27-cosmos-garden.jpg", res:"P", track:"dance", shape:"cosmos", colors:{pc:"#ef8cc0",cc:"#f2c12d"}, points:null, trackLen:null, power:null, flavor:"Tall, wobbly and full of visitors."},
 {num:28, name:"Willow Catkins", latin:"Salix caprea", painting:"art/meadows/28-willow-catkins.jpg", res:"P", track:"buzz", shape:"catkin", colors:{pc:"#dcd85a"}, points:null, trackLen:null, power:null, flavor:"Fuzzy yellow tails on bare branches. Spring's first pollen."},
 {num:29, name:"Pumpkin Patch", latin:"Cucurbita pepo", painting:"art/meadows/29-pumpkin-patch.jpg", res:"P", track:"dance", shape:"star5", colors:{pc:"#f59a1c",cc:"#f6d25a",n:5,heads:1,big:1}, points:null, trackLen:null, power:null, flavor:"Big flowers, big pollen, and later, big pumpkins."},
 {num:30, name:"Daisy Hill", latin:"Leucanthemum vulgare", painting:"art/meadows/30-daisy-hill.jpg", res:"P", track:"buzz", shape:"daisy", colors:{pc:"#ffffff",cc:"#f2c12d"}, points:null, trackLen:null, power:null, flavor:"Loves me, loves me not. The bees love it either way."},
 {num:31, name:"Aster Ridge", latin:"Symphyotrichum novae-angliae", painting:"art/meadows/31-aster-ridge.jpg", res:"P", track:"dance", shape:"aster", colors:{pc:"#8f6fdc",cc:"#f2c12d"}, points:null, trackLen:null, power:null, flavor:"The last big feast before the cold comes."},
 {num:32, name:"Marigold Terrace", latin:"Tagetes erecta", painting:"art/meadows/32-marigold-terrace.jpg", res:"P", track:"buzz", shape:"marigold", colors:{pc:"#f08a12",pc2:"#f7b52c"}, points:null, trackLen:null, power:null, flavor:"Grandma's favorite. Always in bloom."},
 {num:33, name:"Tulip Bed", latin:"Tulipa gesneriana", painting:"art/meadows/33-tulip-bed.jpg", res:"P", track:"dance", shape:"tulip", colors:{pc:"#e5384f"}, points:null, trackLen:null, power:null, flavor:"Step inside the cup and roll in the pollen."},
 {num:34, name:"Coneflower Prairie", latin:"Echinacea purpurea", painting:"art/meadows/34-coneflower-prairie.jpg", res:"P", track:"buzz", shape:"coneflower", colors:{pc:"#e276ab",cc:"#b8521c"}, points:null, trackLen:null, power:null, flavor:"Petals point down, center sticks up. A perfect landing pad."},
 {num:35, name:"Snowdrop Glade", latin:"Galanthus nivalis", painting:"art/meadows/35-snowdrop-glade.jpg", res:"P", track:"dance", shape:"snowdrop", colors:{pc:"#ffffff"}, points:null, trackLen:null, power:null, flavor:"Blooms when nothing else will. A winter gift."},
 {num:36, name:"Forget-me-not Brook", latin:"Myosotis scorpioides", painting:"art/meadows/36-forget-me-not-brook.jpg", res:"P", track:"buzz", shape:"forgetmenot", colors:{pc:"#6c9fe8",cc:"#f4d34a"}, points:null, trackLen:null, power:null, flavor:"Small and blue and impossible to forget."},
 {num:37, name:"Calendula Bed", latin:"Calendula officinalis", painting:"art/meadows/37-calendula-bed.jpg", res:"P", track:"dance", shape:"calendula", colors:{pc:"#f59a14",cc:"#d9650c"}, points:null, trackLen:null, power:null, flavor:"Bright orange buttons that open with the sun."},
 {num:38, name:"Chive Patch", latin:"Allium schoenoprasum", painting:"art/meadows/38-chive-patch.jpg", res:"P", track:"buzz", shape:"chives", colors:{pc:"#b48ad8"}, points:null, trackLen:null, power:null, flavor:"Purple pompoms on the kitchen windowsill."},
 {num:39, name:"Mustard Field", latin:"Sinapis alba", painting:"art/meadows/39-mustard-field.jpg", res:"P", track:"dance", shape:"mustard", colors:{pc:"#f2d11c"}, points:null, trackLen:null, power:null, flavor:"A whole hillside painted yellow."},
 {num:40, name:"Yarrow Bank", latin:"Achillea millefolium", painting:"art/meadows/40-yarrow-bank.jpg", res:"P", track:"buzz", shape:"yarrow", colors:{pc:"#ffffff"}, points:null, trackLen:null, power:null, flavor:"Flat white tables, set for a hundred bees at once."},
];

// Secret missions. Deal two, keep one. bonus comes from the original.
const MISSIONS = [
 {name:"Nectar Hoarder", goal:"Have the most Nectar meadows.", bonus:null, flavor:"Sweet tooth? More like sweet hive."},
 {name:"Pollen Packer", goal:"Have the most Pollen meadows.", bonus:null, flavor:"Baskets so full you can barely fly home."},
 {name:"Royal Jelly", goal:"Have the highest hive level.", bonus:null, flavor:"Long live the queen."},
 {name:"Big Bouquet", goal:"Claim the most meadows of anyone.", bonus:null, flavor:"One of everything, please."},
 {name:"Dance Captain", goal:"Have the most meadows claimed by the Waggle Dance.", bonus:null, flavor:"Left, right, wiggle, repeat."},
 {name:"Loudest Buzz", goal:"Have the most meadows claimed by the Buzz.", bonus:null, flavor:"They heard you three gardens away."},
 {name:"Spring Fling", goal:"Claim 2 of: Crocus Hollow, Snowdrop Glade, Willow Catkins, Cherry Blossom Grove, Bluebell Wood, Tulip Bed.", bonus:null, flavor:"First out of the hive after winter."},
 {name:"Harvest Moon", goal:"Claim 2 of: Sunflower Field, Goldenrod Ditch, Aster Ridge, Heather Moor, Pumpkin Patch.", bonus:null, flavor:"Fill the combs before the frost."},
 {name:"Orchard Friend", goal:"Claim 2 of: Apple Orchard, Cherry Blossom Grove, Orange Grove, Linden Lane, Willow Catkins.", bonus:null, flavor:"The trees remember who helped them fruit."},
 {name:"Herb Garden", goal:"Claim 2 of: Sage Garden, Rosemary Hedge, Mint Corner, Thyme Rockery, Chive Patch.", bonus:null, flavor:"The cook leaves the kitchen window open for you."},
 {name:"Full Combs", goal:"End with at least 5 Nectar and 5 Pollen.", bonus:null, flavor:"Not one empty cell in the hive."},
 {name:"Busy Bees", goal:"End with no bees resting at home.", bonus:null, flavor:"Everyone's out working. Nobody's napping."},
];

// The six faces on every bee die. icon names an icon in art.js.
const DICE = [
 {id:"fly", icon:"bee", name:"Fly", text:"Move a bee to a meadow. Land on the flower for its action, or join the claim track."},
 {id:"nectar", icon:"nectar", name:"Sip Nectar", text:"Get 1 Nectar for each bee at a Nectar meadow, and for each bee at home."},
 {id:"pollen", icon:"pollen", name:"Dust Pollen", text:"Get 1 Pollen for each bee at a Pollen meadow."},
 {id:"dance", icon:"dance", name:"Waggle Dance", text:"Move one bee up a Waggle Dance claim track."},
 {id:"buzz", icon:"buzz", name:"Buzz", text:"Move one bee up a Buzz claim track."},
 {id:"garden", icon:"garden", name:"Tend the Garden", text:"Use your hive's action, or the power of a meadow you've claimed."},
];

// Words on the cards: [icon, name, what it means]
const TERMS = [
 {icon:"bee", name:"Worker bee", text:"Your playing pieces. They fly out to meadows."},
 {icon:"flower", name:"Meadow", text:"A flower card in the middle of the table, ready to claim."},
 {icon:"nectar", name:"Nectar", text:"Pays to reroll dice. Some meadows make it."},
 {icon:"pollen", name:"Pollen", text:"Pays to follow another hive's die. Some meadows make it."},
 {icon:"dance", name:"Waggle Dance", text:"One of the two ways to move up a claim track."},
 {icon:"buzz", name:"Buzz", text:"The other way to move up a claim track."},
 {icon:"garden", name:"Tend the Garden", text:"Use your hive's action or the power of a meadow you've claimed."},
 {icon:"press", name:"Honey Press", text:"Put two dice in to set a third die to any face. Once a turn."},
 {icon:"crown", name:"Hive level", text:"Grow your hive for more dice, more bees and more points."},
];

// Player hives. All start alike: 4 bees, 1 Pollen and 2 Nectar.
const HIVES = [
 {id:"amber", name:"Amber Hive", color:"#c57a0a", text:"An old oak hollow, dripping with honey."},
 {id:"clover", name:"Clover Hive", color:"#3f8a4a", text:"A white box at the edge of the farm."},
 {id:"heather", name:"Heather Hive", color:"#7a4fb3", text:"A straw skep up on the windy moor."},
 {id:"bluebell", name:"Bluebell Hive", color:"#2f6fb8", text:"Tucked in a stone wall by the woods."},
 {id:"rosehip", name:"Rosehip Hive", color:"#c2416b", text:"Under the eaves of the garden shed."},
];
const START = { bees: 4, nectar: 2, pollen: 1 };

// The solo rival.
const PAPER_NEST = { name: "The Paper Nest", color: "#e8c23a",
  text: "Solo rival. The wasps fly out one die at a time, raid your meadows, and win if their nest reaches the top." };

// Hive levels, confirmed against the original mats. cost = Nectar or Pollen to grow into this level.
const LEVELS = [
 {name:"Bud", cost:null, dice:4, bees:2, points:0},
 {name:"Cell", cost:2, dice:4, bees:3, points:1},
 {name:"Comb", cost:3, dice:5, bees:3, points:2},
 {name:"Hive", cost:4, dice:5, bees:4, points:3},
 {name:"Colony", cost:5, dice:6, bees:4, points:5},
 {name:"Kingdom", cost:6, dice:7, bees:4, points:8},
];

// Resources run from 0 to 7 on the hive mat. Points to win.
const MAX_RESOURCE = 7, TARGET = 21, DICE_TOTAL = 7;

// Awards, kept per player. isNew marks a replacement for an original award the app can't detect.
const AWARDS = [
 {id:"not-a-drop-spilled", name:"Not a Drop Spilled", desc:"Win with exactly 21 points.", note:"Same as the original."},
 {id:"by-a-whisker", name:"By a Whisker", desc:"Win on a tiebreaker.", note:"Same as the original."},
 {id:"empty-combs", name:"Empty Combs", desc:"Win with no Nectar and no Pollen left.", note:"Same as the original."},
 {id:"small-but-mighty", name:"Small but Mighty", desc:"Win after growing your hive no more than twice.", note:"Same as the original."},
 {id:"only-the-finest", name:"Only the Finest", desc:"Win with only top-value meadows.", note:"Same as the original. The top value comes from the original cards."},
 {id:"wildflower-mix", name:"Wildflower Mix", desc:"Win with no meadow worth more than 2 points.", note:"Same as the original."},
 {id:"queen-of-the-meadow", name:"Queen of the Meadow", desc:"Win by 10 or more points.", note:"Same as the original."},
 {id:"overflowing", name:"Overflowing", desc:"Win with Nectar and Pollen both full.", note:"Same as the original."},
 {id:"night-shift", name:"Night Shift", desc:"Win between 8 pm and 6 am.", note:"Same as the original. The device's clock does the checking."},
 {id:"no-second-tries", name:"No Second Tries", desc:"Win without rerolling any dice.", note:"Same as the original. The game tracks it, so there's no need to announce it."},
 {id:"own-path", name:"Own Path", desc:"Win without following anyone's die.", note:"Same as the original. The game tracks it too."},
 {id:"wasp-swatter", name:"Wasp Swatter", desc:"Beat the Paper Nest in a solo game.", note:"New. Replaces playing outside.", isNew:true},
 {id:"full-hive-house", name:"Full Hive House", desc:"Win a game with 4 or 5 players.", note:"New. Replaces playing at a convention.", isNew:true},
 {id:"clean-sweep", name:"Clean Sweep", desc:"Win 3 games in a row.", note:"New. Replaces playing in another country.", isNew:true},
 {id:"targames-champion", name:"TarGames Champion", desc:"Win Bee Kingdom, solve an Expert Sudoku and solve a Hard Trail.", note:"New. Replaces the cross-game award, using our own games.", isNew:true},
];

root.BeeCards = { MEADOWS, MISSIONS, DICE, TERMS, HIVES, START, PAPER_NEST, LEVELS, MAX_RESOURCE, TARGET, DICE_TOTAL, AWARDS };
})(window);
