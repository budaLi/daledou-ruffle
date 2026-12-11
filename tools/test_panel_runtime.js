const childProcess = require("child_process");
const fs = require("fs");

function makeElement() {
  const classes = new Set();
  return {
    style: {},
    dataset: {},
    innerHTML: "",
    textContent: "",
    value: "",
    disabled: false,
    classList: {
      add: value => classes.add(value),
      remove: value => classes.delete(value),
      contains: value => classes.has(value)
    },
    addEventListener() {},
    scrollTo() {}
  };
}

function fetchPanel(path) {
  return childProcess
    .execFileSync("python", ["tools/fetch_panel_text.py", path], {
      maxBuffer: 6 * 1024 * 1024
    })
    .toString("utf8");
}

function main() {
  const html = fs.readFileSync(
    "android/build/src/main/assets/game-panel/index.html",
    "utf8"
  );
  let script = html.match(/<script>([\s\S]*)<\/script>/)[1];
  script = script.replace("setTimeout(loadPanel, 30);", "");
  script += `
    return {
      parseResponse,
      renderCharacterOverview,
      renderCharacterWeapons,
      buildCharacterWeapons,
      renderCharacterRelations,
      renderCharacterBadges,
      renderTower,
      renderWorld,
      renderVip,
      renderShopCard,
      renderBagCard,
      renderUpgradeCard,
      renderMercenaryCard,
      renderRankingCard,
      openDetail,
      state,
      content,
      detailBody
    };
  `;

  const elements = new Map();
  const document = {
    getElementById(id) {
      if (!elements.has(id)) elements.set(id, makeElement());
      return elements.get(id);
    },
    querySelector() {
      return null;
    },
    addEventListener() {}
  };
  const windowObject = {};
  const fakeLocation = { search: "?panel=character&tab=overview" };
  const DldPanel = {
    getQq: () => "1364826576",
    close() {},
    fetchAsync() {},
    buyItemAsync() {}
  };
  const api = new Function(
    "window",
    "document",
    "location",
    "DldPanel",
    "confirm",
    "console",
    script
  )(
    windowObject,
    document,
    fakeLocation,
    DldPanel,
    () => true,
    console
  );

  const character = api.parseResponse(fetchPanel(
    "/cgi-bin/petpk?cmd=visit&puin=1364826576&kind=1"
  ));
  const applications = api.parseResponse(fetchPanel(
    "/cgi-bin/petpk?cmd=friend_change&op=getapplylist"
  ));
  const weapons = api.parseResponse(fetchPanel(
    "/cgi-bin/petpk?cmd=updatelist"
  ));

  api.state.panel = "character";
  api.state.tab = "overview";
  api.state.extra = { friendApplications: applications };
  api.renderCharacterOverview(character);

  api.state.tab = "weapons";
  api.state.extra = { weaponCatalog: weapons };
  const characterWeapons = api.buildCharacterWeapons(character);
  api.renderCharacterWeapons(character);

  api.state.tab = "relations";
  api.state.extra = { friendApplications: applications };
  api.renderCharacterRelations(character);

  api.state.tab = "badges";
  api.renderCharacterBadges(character);

  const tower = api.parseResponse(
    fetchPanel("/cgi-bin/petpk?cmd=towerfight&type=3")
  );
  api.state.panel = "tower";
  api.renderTower(tower);

  const world = api.parseResponse(
    fetchPanel("/cgi-bin/petpk?cmd=thronesbattle")
  );
  api.state.panel = "world";
  api.state.rows = world.camps;
  api.renderWorld(world);

  const vip = api.parseResponse(
    fetchPanel("/cgi-bin/petpk?cmd=ledouvip")
  );
  const vipShop = api.parseResponse(fetchPanel(
    "/cgi-bin/petpk?cmd=view&kind=0&sub=2&shop=0&page=1&type=1"
    + "&selfuin=1364826576"
  ));
  api.state.panel = "vip";
  api.state.extra = { shop: vipShop };
  api.renderVip(vip);

  const shop = api.parseResponse(fetchPanel(
    "/cgi-bin/petpk?cmd=view&kind=0&sub=2&shop=0&page=1&type=1"
    + "&selfuin=1364826576"
  ));
  api.state.panel = "shop";
  api.state.tab = "1";
  api.state.rows = shop.info;
  api.state.filteredRows = shop.info;

  const bag = api.parseResponse(fetchPanel(
    "/cgi-bin/petpk?cmd=view&kind=0&sub=2&type=4&selfuin=1364826576"
  ));
  api.state.panel = "bag";
  api.state.rows = bag.bag;
  api.state.filteredRows = bag.bag;

  const upgrade = api.parseResponse(fetchPanel(
    "/cgi-bin/petpk?cmd=updatelist"
  ));
  api.state.panel = "upgrade";
  api.state.tab = "strengthen";
  api.state.data = upgrade;
  api.state.rows = upgrade.item;
  api.state.filteredRows = upgrade.item;

  const cards = [
    api.renderShopCard(shop.info[0], 0),
    api.renderBagCard(bag.bag[0], 0),
    api.renderUpgradeCard(upgrade.item[0], 0)
  ];
  const astrolabe = api.parseResponse(fetchPanel(
    "/cgi-bin/petpk?cmd=astrolabe&op=index"
  ));
  const emptySocketStar = astrolabe.stars.find(star =>
    star.activated === "1" && star.sockets.some(socket => socket.gem === "0")
  ) || astrolabe.stars[0];
  api.state.panel = "upgrade";
  api.state.tab = "astrolabe";
  api.state.data = astrolabe;
  api.state.rows = astrolabe.stars;
  const astrolabeCard = api.renderUpgradeCard(emptySocketStar, 0);
  const mercenary = api.parseResponse(fetchPanel(
    "/cgi-bin/petpk?cmd=newmercenary"
  ));
  api.state.panel = "mercenary";
  api.state.data = mercenary;
  api.state.rows = mercenary.array;
  api.state.filteredRows = mercenary.array;
  const mercenaryCard = api.renderMercenaryCard(mercenary.array[0], 0);
  const ranking = api.parseResponse(fetchPanel(
    "/cgi-bin/petpk?cmd=rank&kind=4&page=1&sev=1"
  ));
  api.state.panel = "ranking";
  api.state.tab = "4";
  api.state.rows = ranking.list;
  api.state.filteredRows = ranking.list;
  const rankingCard = api.renderRankingCard(ranking.list[0], 0);
  api.state.panel = "shop";
  api.state.tab = "1";
  api.state.rows = shop.info;
  api.state.filteredRows = shop.info;
  api.openDetail(0);
  const detailImage = api.detailBody.innerHTML.includes("fightimg.pet.qq.com");

  console.log(JSON.stringify({
    character: character.result,
    applications: applications.apply.length,
    weapons: weapons.item.length + weapons.item1.length,
    characterWeapons: characterWeapons.length,
    rendered: api.content.innerHTML.length,
    cards: cards.map(value => value.length),
    astrolabeCard: astrolabeCard.length,
    astrolabeMosaic: astrolabeCard.includes("openStarMosaic"),
    mercenaries: mercenary.array.length,
    mercenaryCard: mercenaryCard.includes("查看与操作"),
    rankingRows: ranking.list.length,
    rankingSingleRow: rankingCard.includes("ranking-row"),
    detailImage,
    vipLevel: vip.lvl,
    scrolls: upgrade.gold_scroll_num,
    spent: upgrade.hjjz_cost
  }));
}

try {
  main();
} catch (error) {
  console.error(error.stack || error.message);
  process.exitCode = 1;
}
