-- Current game-version adaptation profile.
-- Version-sensitive values live here (mirrored in profile.json); business modules read this table.
local classNames = { 'Wizard', 'Rogue', 'Ranger', 'Fighter', 'Cleric', 'Barbarian', 'Bard', 'Warlock', 'Druid', 'Sorcerer' }
local classKeys = {
  'Id_PlayerCharacter_Wizard', 'Id_PlayerCharacter_Rogue', 'Id_PlayerCharacter_Ranger',
  'Id_PlayerCharacter_Fighter', 'Id_PlayerCharacter_Cleric', 'Id_PlayerCharacter_Barbarian',
  'Id_PlayerCharacter_Bard', 'Id_PlayerCharacter_Warlock', 'Id_PlayerCharacter_Druid',
  'Id_PlayerCharacter_Sorcerer',
}

return {
  gameVersion = '0.18.163.11282',
  classNames = classNames,
  classKeys = classKeys,
  extraClasses = {
    { id = 'Id_PlayerCharacter_Summoner', key = 'DesignDataPlayerCharacter:Id_PlayerCharacter_Summoner', enabled = 0 },
  },
  defaults = { classId = 4, map = 'crypt-vault', difficulty = 'normal' },
  trainingHost = '/Game/DungeonCrawler/Maps/Dungeon/Layouts/Arena/Arena_Crypt_Vault_P',
  trainingDefaultRoom = 'Id_DungeonModule_Crypt_DarkRitualRoom_01',
  bossNames = {
    'SkeletonWarlord', 'Lich', 'GhostKing', 'CaveTroll', 'MagmaWyvern', 'Banshee', 'CentaurDemon',
    'AncientStingray', 'Bladehand', 'Cyclops', 'DemonOverseer', 'FireColossus', 'FrostWyvern', 'SpectralKnight',
  },
  paths = {
    generatedRoot = '/Game/DungeonCrawler/Data/Generated/V2/',
    monsterRoot = '/Game/DungeonCrawler/Data/Generated/V2/Monster/Monster/',
    itemRoot = '/Game/DungeonCrawler/Data/Generated/V2/Item/Item/',
    itemPropertyRoot = '/Game/DungeonCrawler/Data/Generated/V2/ItemProperty/ItemProperty/',
    playerCharacterBase = '/Game/DungeonCrawler/Data/Generated/V2/PlayerCharacter/PlayerCharacter/',
    legacyPlayerCharacterBase = '/Game/DungeonCrawler/Data/Generated/DT_PlayerCharacter/PlayerCharacter/',
    playerDungeon = '/Game/DungeonCrawler/Characters/Player/BP_PlayerCharacterDungeon.BP_PlayerCharacterDungeon_C',
    playerCharacter = '/Game/DungeonCrawler/Characters/Player/BP_PlayerCharacter.BP_PlayerCharacter_C',
    playerPreInit = '/Game/DungeonCrawler/Characters/Player/BP_PlayerCharacter.BP_PlayerCharacter_C:ReceivePreInitializeComponents',
    tutorialGameMode = '/Game/DungeonCrawler/Core/Game/BP_GameModeTutorial.BP_GameModeTutorial_C',
    tutorialGameModeClass = 'BP_GameModeTutorial_C',
    dungeonPawnClass = 'BP_PlayerCharacterDungeon_C',
    dungeonExit = '/Game/DungeonCrawler/Props/Common/Trigger/DungeonExit/BP_DungeonExitBase.BP_DungeonExitBase_C:OnExit',
    lobbyMap = '/Game/DungeonCrawler/Maps/Lobby_P',
    trainingMagmaBossLevel = '/Game/DungeonCrawler/Maps/Dungeon/Modules/Firedeep/MagmaFalls/Firedeep_MagmaFalls_BossTest_D',
    trainingMagmaRoom = 'Id_DungeonModule_Firedeep_MagmaFalls',
  },
  gameExe = 'DungeonCrawler/Binaries/Win64/DungeonCrawler.exe',
  profiles = {
    source = {
      id = 'dad-0.18.163.11282-2106e101-source',
      gameExeBytes = 275902952,
      gameExeSha256 = '2106e101f3d01cad0d941371bbf648e58419c94185a1bd3f7b0d5e6e3cf9eaaa',
    },
    final = {
      id = 'dad-0.18.163.11282-103182c9',
      gameExeBytes = 275902952,
      gameExeSha256 = '103182c9894d276b0a2febf0ebd4fa61561bfccb69ad66d3965e44ccbeaa5df7',
    },
  },
  catalog = {
    build = '0.18.163.11282',
    profile = '0.18.163.11282',
  },
}
