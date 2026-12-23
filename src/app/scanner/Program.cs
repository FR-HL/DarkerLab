using System.Globalization;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using CUE4Parse.Compression;
using CUE4Parse.Encryption.Aes;
using CUE4Parse.FileProvider;
using CUE4Parse.MappingsProvider.Usmap;
using CUE4Parse.UE4.Assets.Objects;
using CUE4Parse.UE4.Assets.Objects.Properties;
using CUE4Parse.UE4.Objects.Core.Misc;
using CUE4Parse.UE4.Versions;
using SkiaSharp;

try
{
    if (args.Length == 2 && args[0] == "--prepare-monsters") return PortraitThumbnails.Build(args[1]);
    if (args.Length == 2 && args[0] == "--prepare-icons") return IconThumbnails.Build(args[1]);
    if (args.Length == 2 && args[0] == "--prepare-web") return WebArt.Build(args[1]);
    return new Scanner(args).Run();
}
catch (Exception error) { Console.Error.WriteLine("SCAN ERROR: " + error.Message); return 1; }

sealed class Scanner
{
    const int Schema = 1;
    string[] ClassKeys = [];
    static readonly (string Key, string Directory, string Field)[] Categories = [
        ("skill", "Skill/Skill", "Skills"), ("perk", "Perk/Perk", "Perks"),
        ("spell", "Spell/Spell", "Spells"), ("music", "Music/Music", "Musics"), ("shift", "ShapeShift/ShapeShift", "ShapeShifts")];
    readonly Dictionary<string, string> options = new(StringComparer.Ordinal);
    readonly Dictionary<string, Dictionary<string, Dictionary<string, object>>> data = new();
    DefaultFileProvider provider = null!;
    string root = "", gameRoot = "", build = "", language = "";
    int readDone, readTotal, lastProgress = -1;
    JsonElement spec;
    void Progress(int percent)
    {
        percent = Math.Clamp(percent, 0, 100);
        if (percent == lastProgress) return;
        lastProgress = percent;
        Console.Error.WriteLine("PROGRESS " + percent + " 100");
    }
    public Scanner(string[] args)
    {
        for (int i = 0; i < args.Length; i += 2)
        {
            if (!args[i].StartsWith("--") || i + 1 == args.Length) throw new ArgumentException("Expected --root DIR --game-dir DIR --output FILE --language zh|en");
            options.Add(args[i][2..], args[i + 1]);
        }
    }
    string Option(string key) => options.TryGetValue(key, out var value) && value.Length > 0 ? value : throw new ArgumentException("Missing --" + key);
    string Under(string relative)
    {
        var path = Path.GetFullPath(Path.Combine(root, relative));
        if (!path.StartsWith(root + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase)) throw new InvalidDataException("Scanner dependency escapes workspace: " + relative);
        return path;
    }
    static LuaTable ReadLuaTable(string path, string name)
    {
        try { return LuaTableParser.Parse(File.ReadAllText(path)); }
        catch (InvalidDataException error) { throw new InvalidDataException("Invalid " + name + ": " + error.Message); }
    }
    static object? LuaField(LuaTable table, string key, string source)
    {
        if (!table.Named.TryGetValue(key, out var value))
            throw new InvalidDataException(source + " missing field: " + key);
        return value;
    }
    static LuaTable LuaArray(object? value, string path, string source)
    {
        if (value is not LuaTable table || table.Named.Count > 0)
            throw new InvalidDataException(source + " field is not an array: " + path);
        return table;
    }
    static void MatchJsonToLua(JsonElement json, object? lua, string path, string source)
    {
        switch (json.ValueKind)
        {
            case JsonValueKind.Object:
                if (lua is not LuaTable objectTable || objectTable.Items.Count > 0)
                    throw new InvalidDataException(source + " is out of sync with Lua: expected table at " + path);
                foreach (var property in json.EnumerateObject())
                {
                    if (!objectTable.Named.TryGetValue(property.Name, out var value))
                        throw new InvalidDataException(source + " is out of sync with Lua: missing key " + path + "." + property.Name);
                    MatchJsonToLua(property.Value, value, path + "." + property.Name, source);
                }
                break;
            case JsonValueKind.Array:
                if (lua is not LuaTable arrayTable || arrayTable.Named.Count > 0)
                    throw new InvalidDataException(source + " is out of sync with Lua: expected array at " + path);
                if (arrayTable.Items.Count != json.GetArrayLength())
                    throw new InvalidDataException(source + " is out of sync with Lua: array length differs at " + path);
                int index = 0;
                foreach (var item in json.EnumerateArray())
                    MatchJsonToLua(item, arrayTable.Items[index++], path + "[" + (index - 1) + "]", source);
                break;
            case JsonValueKind.String:
                if (lua is not string text || text != (json.GetString() ?? ""))
                    throw new InvalidDataException(source + " is out of sync with Lua: string differs at " + path);
                break;
            case JsonValueKind.Number:
                if (lua is not double number || number != json.GetDouble())
                    throw new InvalidDataException(source + " is out of sync with Lua: number differs at " + path);
                break;
            case JsonValueKind.True:
            case JsonValueKind.False:
                if (lua is not bool boolean || boolean != json.GetBoolean())
                    throw new InvalidDataException(source + " is out of sync with Lua: boolean differs at " + path);
                break;
            case JsonValueKind.Null:
                if (lua is not null)
                    throw new InvalidDataException(source + " is out of sync with Lua: null differs at " + path);
                break;
            default:
                throw new InvalidDataException(source + " has unsupported JSON at " + path);
        }
    }
    JsonElement MapSource()
    {
        // maps.json is the machine-readable mirror of maps.lua; compare keys, arrays and scalar values.
        var source = Json(Under("src/mod/adapt/maps.json"));
        var lua = ReadLuaTable(Under("src/mod/adapt/maps.lua"), "maps.lua");
        string version = source.TryGetProperty("build", out var buildValue) ? buildValue.GetString() ?? "" : "";
        if (version != build) throw new InvalidDataException("Map adaptation build mismatch: " + version + " != " + build);
        foreach (var property in source.EnumerateObject())
            MatchJsonToLua(property.Value, LuaField(lua, property.Name, "maps.lua"), property.Name, "maps.json");
        return source.Clone();
    }
    JsonElement ProfileSource()
    {
        // profile.json is the machine-readable mirror of profile.lua; compare structure and values.
        var source = Json(Under("src/mod/adapt/profile.json"));
        var lua = ReadLuaTable(Under("src/mod/adapt/profile.lua"), "profile.lua");
        if (source.GetProperty("schema").GetInt32() != 1) throw new InvalidDataException("profile.json schema must be 1");
        string version = source.GetProperty("build").GetString() ?? "";
        if (version != build) throw new InvalidDataException("Profile adaptation build mismatch: " + version + " != " + build);
        if (LuaField(lua, "gameVersion", "profile.lua") is not string luaVersion || luaVersion != version)
            throw new InvalidDataException("profile.json build is out of sync with profile.lua gameVersion");
        var classes = source.GetProperty("classes").EnumerateArray().ToArray();
        if (classes.Length == 0) throw new InvalidDataException("profile.json has no classes");
        var classNames = LuaArray(LuaField(lua, "classNames", "profile.lua"), "classNames", "profile.lua");
        var classKeys = LuaArray(LuaField(lua, "classKeys", "profile.lua"), "classKeys", "profile.lua");
        if (classNames.Items.Count != classes.Length || classKeys.Items.Count != classes.Length)
            throw new InvalidDataException("profile.json classes are out of sync with profile.lua classNames/classKeys");
        for (int index = 0; index < classes.Length; index++)
        {
            var row = classes[index];
            int id = row.GetProperty("id").GetInt32();
            string name = row.GetProperty("name").GetString() ?? "";
            string key = row.GetProperty("key").GetString() ?? "";
            if (id != index + 1 || name.Length == 0 || key.Length == 0)
                throw new InvalidDataException("Invalid class row in profile.json");
            if (classNames.Items[index] is not string luaName || luaName != name || classKeys.Items[index] is not string luaKey || luaKey != key)
                throw new InvalidDataException("profile.json is out of sync with profile.lua class row: " + name + "/" + key);
        }
        var extraClasses = source.GetProperty("extraClasses").EnumerateArray().ToArray();
        foreach (var row in extraClasses)
        {
            string id = row.GetProperty("id").GetString() ?? "";
            string key = row.GetProperty("key").GetString() ?? "";
            if (id.Length == 0 || key != QStringPrefix + id)
                throw new InvalidDataException("Invalid extraClasses row in profile.json: " + id);
        }
        var defaults = source.GetProperty("defaults");
        int defaultClass = defaults.GetProperty("classId").GetInt32();
        string defaultMap = defaults.GetProperty("map").GetString() ?? "";
        string defaultDifficulty = defaults.GetProperty("difficulty").GetString() ?? "";
        if (defaultClass < 1 || defaultClass > classes.Length || defaultMap.Length == 0 || defaultDifficulty is not ("normal" or "highroller"))
            throw new InvalidDataException("Invalid profile.json defaults");
        foreach (var property in source.EnumerateObject())
        {
            if (property.Name is "schema" or "build" or "classes") continue;
            MatchJsonToLua(property.Value, LuaField(lua, property.Name, "profile.lua"), property.Name, "profile.json");
        }
        return source.Clone();
    }
    const string QStringPrefix = "DesignDataPlayerCharacter:";
    static JsonElement Json(string path) => JsonDocument.Parse(File.ReadAllText(path)).RootElement.Clone();
    static string Hash(string path) { using var stream = File.OpenRead(path); return Convert.ToHexString(SHA256.HashData(stream)).ToLowerInvariant(); }
    public int Run()
    {
        root = Path.GetFullPath(Option("root")).TrimEnd(Path.DirectorySeparatorChar);
        gameRoot = Path.GetFullPath(Option("game-dir")).TrimEnd(Path.DirectorySeparatorChar);
        language = Option("language");
        if (language is not ("zh" or "en")) throw new ArgumentException("Unsupported language: " + language);
        var output = Path.GetFullPath(Option("output"));
        var registry = Json(Under("src/mod/adapt/game.json"));
        build = registry.GetProperty("active").GetProperty("gameVersion").GetString()!;
        var profileSource = ProfileSource();
        var mapSource = MapSource();
        var protocol = ReadLuaTable(Under("src/mod/adapt/protocol.lua"), "protocol.lua");
        if (LuaField(protocol, "build", "protocol.lua") is not string protocolBuild || protocolBuild != build)
            throw new InvalidDataException("protocol.lua build mismatch: expected " + build);
        if (LuaField(protocol, "host", "protocol.lua") is not string protocolHost || protocolHost.Length == 0)
            throw new InvalidDataException("protocol.lua host missing");
        foreach (var field in new[] { "protocolVersion", "tcpPort", "httpPort", "udpPort" })
            if (LuaField(protocol, field, "protocol.lua") is not double)
                throw new InvalidDataException("protocol.lua numeric field missing: " + field);
        ClassKeys = profileSource.GetProperty("classes").EnumerateArray().Select(row => row.GetProperty("key").GetString()!).ToArray();
        var loadoutSource = Json(Under("src/mod/adapt/loadouts.json"));
        var loadoutRows = loadoutSource.GetProperty("loadouts").EnumerateArray().ToArray();
        if (loadoutSource.GetProperty("schema").GetInt32() != 1 || loadoutRows.Length == 0)
            throw new InvalidDataException("Invalid loadouts.json");
        foreach (var row in loadoutRows)
        {
            foreach (var field in new[] { "nameZh", "nameEn", "classNameZh", "classNameEn", "classId", "primary" })
                if (string.IsNullOrWhiteSpace(row.GetProperty(field).GetString()))
                    throw new InvalidDataException("loadouts.json missing field: " + field);
            if (!ClassKeys.Contains(row.GetProperty("classId").GetString()!))
                throw new InvalidDataException("loadouts.json references unknown class: " + row.GetProperty("classId").GetString());
            var gear = row.GetProperty("gear");
            if (gear.ValueKind != JsonValueKind.Array || gear.GetArrayLength() != 12)
                throw new InvalidDataException("loadouts.json gear must list 12 slots: " + row.GetProperty("nameEn").GetString());
            foreach (var item in gear.EnumerateArray())
                if (item.ValueKind != JsonValueKind.String)
                    throw new InvalidDataException("loadouts.json gear slot must be a string");
        }
        string defaultMapId = profileSource.GetProperty("defaults").GetProperty("map").GetString()!;
        if (!mapSource.GetProperty("maps").TryGetProperty(defaultMapId, out _))
            throw new InvalidDataException("profile.json default map is missing from maps.json: " + defaultMapId);
        var maps = new Dictionary<string, object>(StringComparer.Ordinal);
        foreach (var entry in mapSource.GetProperty("maps").EnumerateObject())
        {
            var row = new Dictionary<string, object>(StringComparer.Ordinal) { ["id"] = entry.Name };
            foreach (var key in new[] { "name", "path", "highRollerPath", "arena", "slot" })
            {
                if (!entry.Value.TryGetProperty(key, out var field) || field.ValueKind != JsonValueKind.String) continue;
                string value = field.GetString() ?? "";
                if (value.Length > 0) row[key] = value;
            }
            if (!row.ContainsKey("name") || !row.ContainsKey("path")) throw new InvalidDataException("Map adaptation entry is missing name/path: " + entry.Name);
            maps[entry.Name] = row;
        }
        spec = Json(Under("src/build/config/software.json")).GetProperty("scanner").Clone();
        string mapping = Under(spec.GetProperty("mappings").GetString()!);
        if (!File.Exists(mapping)) throw new FileNotFoundException("Scanner structure mapping is missing: " + mapping);
        string mappingHash = Hash(mapping);
        if (mappingHash != spec.GetProperty("mappingSha256").GetString()) throw new InvalidDataException("Scanner structure mapping hash mismatch");
        var manifest = Json(Under(spec.GetProperty("dependencyManifest").GetString()!));
        foreach (var file in manifest.GetProperty("parserFiles").EnumerateArray())
        {
            string name = file.GetProperty("name").GetString()!, dependency = Path.Combine(AppContext.BaseDirectory, name);
            if (!File.Exists(dependency) || Hash(dependency) != file.GetProperty("sha256").GetString()) throw new InvalidDataException("Scanner dependency missing or modified: " + name);
        }
        string exe = Path.Combine(gameRoot, registry.GetProperty("gameExe").GetString()!);
        string exeHash = Hash(exe);
        var active = registry.GetProperty("active");
        var activeIds = new[] { active.GetProperty("sourceProfileId").GetString(), active.GetProperty("finalProfileId").GetString() };
        if (!registry.GetProperty("profiles").EnumerateArray().Any(p => activeIds.Contains(p.GetProperty("id").GetString()) && p.GetProperty("gameVersion").GetString() == build && p.GetProperty("gameExeSha256").GetString() == exeHash))
            throw new InvalidDataException("Selected game does not match the latest active source/final build: " + build);
        string pakRoot = Path.Combine(gameRoot, "DungeonCrawler/Content/Paks");
        var containers = Directory.GetFiles(pakRoot, "*", SearchOption.TopDirectoryOnly).Where(p => Path.GetExtension(p).ToLowerInvariant() is ".pak" or ".utoc" or ".ucas").Order(StringComparer.Ordinal).Select(p => new FileInfo(p)).ToArray();
        if (containers.Length == 0) throw new InvalidDataException("No local game containers found");
        string adaptIdentity = string.Join('|', Directory.EnumerateFiles(Under("src/mod/adapt"), "*", SearchOption.AllDirectories)
            .OrderBy(path => path, StringComparer.OrdinalIgnoreCase)
            .Select(path => Path.GetFileName(path) + "=" + Hash(path)));
        string identity = string.Join('\n', containers.Select(f => f.Name + "|" + f.Length + "|" + f.LastWriteTimeUtc.Ticks)) + "\n" + gameRoot.ToLowerInvariant() + "|" + exeHash + "|" + build + "|" + mappingHash + "|" + language + "|" + Schema + "|" + Hash(typeof(Scanner).Assembly.Location) + "|" + spec.GetRawText() + "|" + adaptIdentity;
        string fingerprint = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(identity))).ToLowerInvariant();
        if (File.Exists(output))
        {
            try
            {
                var cached = Json(output);
                if (cached.GetProperty("schema").GetInt32() == Schema && cached.GetProperty("fingerprint").GetString() == fingerprint && cached.GetProperty("models").EnumerateObject().Count() == 6 && cached.GetProperty("classDefaults").EnumerateObject().Count() == ClassKeys.Length && ImagesValid(cached))
                { Console.WriteLine("CACHE " + output); return 0; }
            }
            catch (JsonException) { }
            catch (KeyNotFoundException) { }
        }
        Console.Error.WriteLine("Scanning local game packages: " + build);
        OodleHelper.Initialize(Path.Combine(AppContext.BaseDirectory, "oo2core_9_win64.dll"));
        using var files = new DefaultFileProvider(gameRoot, SearchOption.AllDirectories, new VersionContainer(Enum.Parse<EGame>(spec.GetProperty("engine").GetString()!)), StringComparer.OrdinalIgnoreCase);
        provider = files;
        provider.ReadScriptData = true;
        provider.MappingsContainer = new FileUsmapTypeMappingsProvider(mapping);
        var aesKey = Environment.GetEnvironmentVariable("DARKERLAB_AES_KEY");
        if (string.IsNullOrWhiteSpace(aesKey) && spec.TryGetProperty("aesKey", out var aesKeyProperty)) aesKey = aesKeyProperty.GetString();
        if (string.IsNullOrWhiteSpace(aesKey)) throw new InvalidOperationException("AES key is not configured. Set DARKERLAB_AES_KEY or a local aesKey in software.json before scanning game packages.");
        provider.Initialize(); provider.SubmitKey(new FGuid(), new FAesKey(aesKey)); provider.PostMount();
        provider.ChangeCulture(language == "zh" ? "zh-Hans" : "en");
        var readSpecs = new[] {
            ("monsters", "Monster/Monster"), ("modules", "Dungeon/DungeonModule"), ("spawners", "Spawner/Spawner"),
            ("classes", "PlayerCharacter/PlayerCharacter"),
            ("items", "Item/Item"), ("pools", "ItemProperty/ItemProperty"), ("types", "ItemProperty/ItemPropertyType"),
            ("requirements", "Item/ItemRequirement"), ("skill", "Skill/Skill"), ("perk", "Perk/Perk"),
            ("spell", "Spell/Spell"), ("music", "Music/Music"), ("shift", "ShapeShift/ShapeShift")
        };
        readTotal = readSpecs.Sum(item => provider.Files.Values.Where(f => f.Path.Contains("/Data/Generated/V2/" + item.Item2 + "/", StringComparison.Ordinal) && f.Path.EndsWith(".uasset", StringComparison.OrdinalIgnoreCase)).DistinctBy(f => f.Path, StringComparer.OrdinalIgnoreCase).Count());
        Progress(1);
        foreach (var (key, directory) in readSpecs) Read(key, directory);
        Progress(70);
        var roomMonsters = new Dictionary<string, SortedSet<string>>(StringComparer.Ordinal);
        var spawnerMonsters = data["spawners"].ToDictionary(p => p.Key, p => Ids(p.Value.GetValueOrDefault("SpawnerItemArray")).Where(id => data["monsters"].ContainsKey(id)).ToArray());
        var spawnerModules = new Dictionary<string, HashSet<string>>(StringComparer.Ordinal);
        var moduleLevels = new Dictionary<string, HashSet<string>>(StringComparer.Ordinal);
        var levelCache = new Dictionary<string, string[]>(StringComparer.OrdinalIgnoreCase);
        int roomDone = 0, roomTotal = Math.Max(1, data["modules"].Count);
        foreach (var (id, module) in data["modules"])
        {
            var monsters = new SortedSet<string>(StringComparer.Ordinal); roomMonsters[id] = monsters;
            var levels = new HashSet<string>(StringComparer.OrdinalIgnoreCase); moduleLevels[id] = levels;
            foreach (var key in new[] { "SubLevelAssetA", "SubLevelAssetD", "SubLevelAssetD_HR", "SubLevelAssetD_S2R", "SubLevelAssetS" })
            {
                string level = Package(Text(module, key)); if (level.Length == 0) continue;
                levels.Add(level);
                if (!levelCache.TryGetValue(level, out var levelSpawners))
                {
                    levelSpawners = provider.LoadPackage(level).GetExports().SelectMany(o => o.Properties).Where(p => p.Name.ToString() == "SpawnerDataAsset").SelectMany(p => Ids(Format(p.Tag))).Distinct(StringComparer.Ordinal).ToArray();
                    levelCache[level] = levelSpawners;
                }
                foreach (var spawner in levelSpawners)
                {
                    if (!spawnerMonsters.TryGetValue(spawner, out var list)) throw new InvalidDataException("Module references unknown spawner: " + spawner);
                    if (!spawnerModules.TryGetValue(spawner, out var owners)) spawnerModules[spawner] = owners = new HashSet<string>(StringComparer.Ordinal);
                    owners.Add(id);
                    foreach (var monster in list) monsters.Add(monster);
                }
            }
            roomDone++;
            Progress(70 + (int)(6.0 * roomDone / roomTotal));
        }
        var mapModules = new Dictionary<string, HashSet<string>>(StringComparer.Ordinal);
        var mapWorlds = new Dictionary<string, HashSet<string>>(StringComparer.OrdinalIgnoreCase);
        foreach (var (mapId, mapValue) in maps)
        {
            var map = (Dictionary<string, object>)mapValue;
            var owners = new HashSet<string>(StringComparer.Ordinal);
            foreach (var field in new[] { "path", "highRollerPath" })
            {
                if (!map.TryGetValue(field, out var value) || value is not string path || path.Length == 0) continue;
                if (!mapWorlds.TryGetValue(path, out var worlds))
                {
                    worlds = provider.LoadPackage(path).GetExports().SelectMany(o => o.Properties).Where(p => p.Name.ToString() == "WorldAsset").Select(p => Package(Format(p.Tag)?.ToString() ?? "")).Where(level => level.Length > 0).ToHashSet(StringComparer.OrdinalIgnoreCase);
                    mapWorlds[path] = worlds;
                }
                foreach (var (moduleId, levels) in moduleLevels) if (levels.Overlaps(worlds)) owners.Add(moduleId);
            }
            mapModules[mapId] = owners;
        }
        var spawners = new Dictionary<string, object>(StringComparer.Ordinal);
        foreach (var (id, spawner) in data["spawners"])
        {
            string mapId = "";
            if (spawnerModules.TryGetValue(id, out var spawnerOwners))
            {
                string[] matched = mapModules.Where(p => p.Value.Overlaps(spawnerOwners)).Select(p => p.Key).ToArray();
                if (matched.Length == 1) mapId = matched[0];
            }
            spawners[id] = new Dictionary<string, object>(spawner, StringComparer.Ordinal) { ["id"] = id, ["mapId"] = mapId };
        }
        Console.Error.WriteLine($"Room relationships read: {roomMonsters.Count}; map relationships read: {mapModules.Count} maps / {spawners.Count} spawners");
        Progress(76);
        var models = new Dictionary<string, string>();
        var monsterRows = new List<string[]>();
        foreach (var (id, m) in data["monsters"])
        {
            string roomId = roomMonsters.FirstOrDefault(p => p.Value.Contains(id)).Key ?? "";
            string kind = Tag(m, "ClassType"), grade = Tag(m, "GradeType");
            monsterRows.Add([id, Text(m, "Name"), LocalTag(kind), LocalTag(grade), roomId.Length > 0 ? "1" : "0", roomId.Length > 0 ? Text(data["modules"][roomId], "Name") : "", "1"]);
        }
        models["panel-monsters.tsv"] = Tsv("DARKERLAB_MONSTERS_V2", monsterRows);
        models["panel-boss-rooms.tsv"] = Tsv("DARKERLAB_ROOMS_V2", data["modules"].Where(p => p.Value.ContainsKey("SubLevelAssetD")).Select(p => new[] { p.Key, Text(p.Value, "Name") }));
        models["panel-classes.tsv"] = Tsv("DARKERLAB_CLASSES_V2", ClassKeys.Select((key, index) => new[] { key, Text(data["classes"][key], "Name"), (index + 1).ToString(), "1" }));
        Progress(79);
        var icons = new ItemIcons(provider, root, fingerprint);
        var abilityDescriptions = new Dictionary<string, string>(StringComparer.Ordinal);
        var descriptions = new AbilityDescriptions(provider);
        int abilityDone = 0, abilityTotal = Math.Max(1, new[] { "perk", "skill", "spell", "music", "shift" }.Sum(kind => data[kind].Values.Count(value => Text(value, "CanUse") != "False")));
        foreach (var (kind, iconProperty) in new[] { ("perk", "PerkIconTexture"), ("skill", "SkillIconTexture"), ("spell", "SpellIconTexture"), ("music", "MusicIconTexture"), ("shift", "ShapeShiftIconTexture") })
        {
            foreach (var (id, ability) in data[kind].Where(p => Text(p.Value, "CanUse") != "False"))
            {
                icons.Add(id, ability, iconProperty);
                string description = descriptions.Read(Text(ability, "DescData"));
                if (description.Length > 0) abilityDescriptions.Add(id, description);
                abilityDone++;
                Progress(79 + (int)(9.0 * abilityDone / abilityTotal));
            }
        }
        Console.Error.WriteLine($"Ability media: {icons.Paths.Count} icons / {abilityDescriptions.Count} descriptions; missing icons={icons.Errors.Count}");
        Progress(88);
        var defaults = new Dictionary<string, object>(); var classProfiles = new Dictionary<string, object>(); var abilities = new StringBuilder("#schema=1\n");
        foreach (var classId in ClassKeys)
        {
            var cls = data["classes"][classId];
            var arrays = new Dictionary<string, string[]>(); var choices = new Dictionary<string, string[]>(); var def = new Dictionary<string, object>();
            abilities.Append("class=").Append(classId).Append('\n');
            foreach (var c in Categories)
            {
                string outputKey = c.Key switch { "shift" => "shapeShifts", "music" => "musics", _ => c.Key + "s" };
                var candidateRows = data[c.Key].Where(p => Ids(p.Value.GetValueOrDefault("Classes")).Contains(classId)).ToArray();
                string[] equipped = Ids(cls.GetValueOrDefault(c.Field));
                foreach (var id in equipped) if (!data[c.Key].ContainsKey(id)) throw new InvalidDataException("Unknown equipped ability: " + id);
                arrays[c.Field] = equipped; choices[outputKey] = candidateRows.Where(p => Text(p.Value, "CanUse") != "False").Select(p => p.Key).ToArray(); def[outputKey] = equipped;
                foreach (var (id, a) in candidateRows)
                {
                    string tier = Text(a, "SpellTier"); if (tier.Length == 0) tier = Text(a, "SkillTier");
                    abilities.AppendJoin('\t', new[] { c.Key, Text(a, "CanUse") == "False" ? "0" : "1", classId, Clean(Text(a, "Name")), id, tier.Length == 0 ? "0" : tier }).Append('\n');
                }
            }
            defaults[classId] = def; classProfiles[classId] = new { name = Text(cls, "Name"), arrays, options = choices };
            Progress(88 + (int)(2.0 * (Array.IndexOf(ClassKeys, classId) + 1) / ClassKeys.Length));
        }
        models["panel-abilities-all.tsv"] = abilities.ToString();
        Progress(90);
        var itemRows = new List<string[]>();
        int itemDone = 0, itemTotal = Math.Max(1, data["items"].Count);
        foreach (var (id, item) in data["items"])
        {
            string slot = Tag(item, "SlotType"), rarityTag = Tag(item, "RarityType"), rarity = rarityTag.Split('.').Last();
            string[] pools = OrderedIds(item.GetValueOrDefault("SecondaryProperties"));
            foreach (var p in pools) if (!data["pools"].ContainsKey(p)) throw new InvalidDataException("Unknown item property pool: " + p);
            foreach (var field in new[] { "PrimaryProperty", "PrimaryPropertyDataAsset", "Requirement" }) foreach (var reference in Ids(item.GetValueOrDefault(field)))
                if (!data[field == "Requirement" ? "requirements" : "pools"].ContainsKey(reference)) throw new InvalidDataException("Unknown item reference: " + reference);
            if (slot.Length > 0) itemRows.Add([id, Text(item, "Name"), Text(item, "ItemType"), "1", rarity, Regex.Replace(id, @"_[1-8]001$", ""), pools.Length.ToString(), LocalTag(rarityTag), slot, string.Join('|', pools)]);
            icons.Add(id, item);
            itemDone++;
            Progress(90 + (int)(6.0 * itemDone / itemTotal));
        }
        models["panel-items.tsv"] = Tsv("DARKERLAB_ITEMS_V2", itemRows);
        Console.Error.WriteLine($"Local icons: {icons.Paths.Count} items and abilities; unavailable={icons.Errors.Count}");
        Progress(96);
        var poolRows = new List<string[]>();
        int poolDone = 0, poolTotal = Math.Max(1, data["pools"].Count);
        foreach (var (id, pool) in data["pools"])
        {
            if (!pool.TryGetValue("ItemPropertyItemArray", out var array) || array is not object[] entries) throw new InvalidDataException("Invalid item property pool: " + id);
            foreach (var entry in entries.Cast<Dictionary<string, object>>())
            {
                string typeId = Ids(entry.GetValueOrDefault("PropertyTypeId")).Single();
                var type = data["types"][typeId]; string tag = Tag(type, "PropertyType");
                int min = int.Parse(Text(entry, "MinValue"), CultureInfo.InvariantCulture), max = int.Parse(Text(entry, "MaxValue"), CultureInfo.InvariantCulture);
                if (min > max) throw new InvalidDataException("Invalid property range: " + id);
                string propertyId = typeId["Id_ItemPropertyType_".Length..];
                poolRows.Add([id, propertyId, LocalTag(tag), min.ToString(CultureInfo.InvariantCulture), max.ToString(CultureInfo.InvariantCulture)]);
            }
            poolDone++;
            Progress(96 + (int)(3.0 * poolDone / poolTotal));
        }
        models["panel-property-pools.tsv"] = Tsv("DARKERLAB_POOLS_V2", poolRows);
        Progress(99);
        var envelope = new { schema = Schema, build, gameRoot, language, fingerprint, models, classDefaults = defaults,
            classProfiles = new { source = "current_pak_original_fields", classes = classProfiles },
            abilityDescriptions, maps, spawners,
            counts = data.ToDictionary(p => p.Key, p => p.Value.Count),
            items = data["items"], propertyTypes = data["types"], propertyPools = data["pools"], requirements = data["requirements"], itemIcons = icons.Paths, imageErrors = icons.Errors };
        var after = Directory.GetFiles(pakRoot, "*", SearchOption.TopDirectoryOnly).Where(p => Path.GetExtension(p).ToLowerInvariant() is ".pak" or ".utoc" or ".ucas").Order(StringComparer.Ordinal).Select(p => new FileInfo(p)).ToArray();
        if (!containers.Select(f => f.Name + "|" + f.Length + "|" + f.LastWriteTimeUtc.Ticks).SequenceEqual(after.Select(f => f.Name + "|" + f.Length + "|" + f.LastWriteTimeUtc.Ticks))) throw new IOException("Game containers changed during scanning; scan again after the update completes");
        Directory.CreateDirectory(Path.GetDirectoryName(output)!);
        string stage = output + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try { File.WriteAllText(stage, JsonSerializer.Serialize(envelope), new UTF8Encoding(false)); File.Move(stage, output, true); }
        finally { if (File.Exists(stage)) File.Delete(stage); }
        Progress(100);
        Console.WriteLine("SCANNED " + output); return 0;
    }
    bool ImagesValid(JsonElement cached)
    {
        var icons = cached.GetProperty("itemIcons");
        return icons.ValueKind == JsonValueKind.Object && icons.EnumerateObject().Any();
    }
    void Read(string key, string directory)
    {
        string segment = "/Data/Generated/V2/" + directory + "/";
        var rows = new Dictionary<string, Dictionary<string, object>>(StringComparer.Ordinal);
        foreach (var file in provider.Files.Values.Where(f => f.Path.Contains(segment, StringComparison.Ordinal) && f.Path.EndsWith(".uasset", StringComparison.OrdinalIgnoreCase)).DistinctBy(f => f.Path, StringComparer.OrdinalIgnoreCase).OrderBy(f => f.Path, StringComparer.Ordinal))
        {
            string id = Path.GetFileNameWithoutExtension(file.Path);
            var properties = provider.LoadPackage(file.Path).GetExports().SelectMany(o => o.Properties).GroupBy(p => p.Name.ToString()).ToDictionary(g => g.Key, g => Format(g.First().Tag));
            if (properties.Count == 0 && key != "requirements") throw new InvalidDataException("Asset has no decoded fields: " + file.Path);
            rows.Add(id, properties);
            readDone++;
            Progress(1 + (int)(69.0 * readDone / Math.Max(1, readTotal)));
        }
        if (rows.Count == 0) throw new InvalidDataException("No assets decoded in " + segment);
        data[key] = rows; Console.Error.WriteLine("Read " + key + ": " + rows.Count);
    }
    string LocalTag(string tag)
    {
        string value = provider.Internationalization.SafeGet("DC", "Text_Code_DCDataBlueprintLibrary_" + tag.Replace('.', '_'));
        return value.Length > 0 ? value : tag;
    }
    static string Text(Dictionary<string, object> row, string key) => row.TryGetValue(key, out var value) ? value.ToString() ?? "" : "";
    static string Tag(Dictionary<string, object> row, string key) => row.TryGetValue(key, out var value) && value is Dictionary<string, object> tag ? Text(tag, "TagName") : "";
    static string[] OrderedIds(object? value)
    {
        if (value is object[] array) return array.SelectMany(OrderedIds).ToArray();
        return Regex.Matches(JsonSerializer.Serialize(value), @"Id_[A-Za-z0-9_]+").Select(m => m.Value).Distinct(StringComparer.Ordinal).ToArray();
    }
    static string[] Ids(object? value) => OrderedIds(value).Distinct(StringComparer.Ordinal).ToArray();
    static string Clean(string value) => value.Replace('\t', ' ').Replace('\r', ' ').Replace('\n', ' ');
    static string Tsv(string header, IEnumerable<string[]> rows) => header + "\n" + string.Join('\n', rows.Select(r => string.Join('\t', r.Select(Clean)))) + "\n";
    internal static string Package(string value)
    {
        if (value.Length == 0) return "";
        var quoted = Regex.Match(value, "'([^']+)'"); if (quoted.Success) value = quoted.Groups[1].Value;
        int dot = value.LastIndexOf('.'); if (dot > value.LastIndexOf('/')) value = value[..dot];
        return value;
    }
    internal static object Format(object? value)
    {
        if (value is null) return "";
        if (value is TextProperty text) return text.Value?.Text ?? "";
        if (value is ArrayProperty a && a.Value?.Properties is { } av) return av.Select(Format).ToArray();
        if (value is MapProperty m && m.Value?.Properties is { } mv) return mv.Select(e => new { key = Format(e.Key), value = Format(e.Value) }).ToArray();
        IEnumerable<FPropertyTag>? inner = value switch { FStructFallback f => f.Properties, StructProperty { Value.StructType: FStructFallback f } => f.Properties, _ => null };
        if (inner is not null) return inner.ToDictionary(p => p.Name.ToString(), p => Format(p.Tag));
        return Regex.Replace(value.ToString() ?? "", @" \([^)]*\)$", "");
    }
}
sealed class LuaTable
{
    public Dictionary<string, object?> Named { get; } = new(StringComparer.Ordinal);
    public List<object?> Items { get; } = new();
}
sealed class LuaTableParser
{
    readonly string text;
    readonly Dictionary<string, object?> locals = new(StringComparer.Ordinal);
    int position;
    LuaTableParser(string text) { this.text = text; }
    public static LuaTable Parse(string text)
    {
        var parser = new LuaTableParser(text);
        while (true)
        {
            parser.Skip();
            if (parser.AtEnd) throw new InvalidDataException("Lua adaptation file has no return table");
            if (parser.TryKeyword("local"))
            {
                parser.Skip();
                string name = parser.ReadIdentifier();
                parser.Skip();
                parser.Expect('=');
                parser.Skip();
                parser.locals[name] = parser.ParseValue();
                continue;
            }
            if (parser.TryKeyword("return"))
            {
                parser.Skip();
                var value = parser.ParseValue();
                parser.Skip();
                if (!parser.AtEnd) throw new InvalidDataException("Unexpected trailing content after return table");
                return value as LuaTable ?? throw new InvalidDataException("Lua adaptation file does not return a table");
            }
            throw new InvalidDataException("Unexpected top-level Lua content near: " + parser.Near());
        }
    }
    bool AtEnd => position >= text.Length;
    string Near() => text.Substring(position, Math.Min(32, text.Length - position)).Replace('\r', ' ').Replace('\n', ' ');
    void Skip()
    {
        while (true)
        {
            while (position < text.Length && char.IsWhiteSpace(text[position])) position++;
            if (position + 1 < text.Length && text[position] == '-' && text[position + 1] == '-')
            {
                while (position < text.Length && text[position] != '\n') position++;
                continue;
            }
            break;
        }
    }
    bool TryKeyword(string word)
    {
        Skip();
        if (position + word.Length > text.Length || string.CompareOrdinal(text, position, word, 0, word.Length) != 0) return false;
        int end = position + word.Length;
        if (end < text.Length && (char.IsLetterOrDigit(text[end]) || text[end] == '_')) return false;
        position = end;
        return true;
    }
    void Expect(char expected)
    {
        Skip();
        if (AtEnd || text[position] != expected) throw new InvalidDataException("Expected '" + expected + "' near: " + Near());
        position++;
    }
    static bool IsIdentStart(char value) => char.IsLetter(value) || value == '_';
    static bool IsIdentPart(char value) => char.IsLetterOrDigit(value) || value == '_';
    string ReadIdentifier()
    {
        Skip();
        if (AtEnd || !IsIdentStart(text[position])) throw new InvalidDataException("Expected identifier near: " + Near());
        int start = position++;
        while (position < text.Length && IsIdentPart(text[position])) position++;
        return text[start..position];
    }
    object? ParseValue()
    {
        Skip();
        if (AtEnd) throw new InvalidDataException("Unexpected end of Lua adaptation file");
        char current = text[position];
        if (current == '{') return ParseTable();
        if (current is '\'' or '"') return ParseString();
        if (current == '-' || char.IsDigit(current)) return ParseNumber();
        if (IsIdentStart(current))
        {
            string word = ReadIdentifier();
            return word switch
            {
                "true" => true,
                "false" => false,
                "nil" => null,
                _ => locals.TryGetValue(word, out var value) ? value : throw new InvalidDataException("Unknown Lua identifier: " + word)
            };
        }
        throw new InvalidDataException("Unexpected Lua value near: " + Near());
    }
    LuaTable ParseTable()
    {
        Expect('{');
        var table = new LuaTable();
        while (true)
        {
            Skip();
            if (AtEnd) throw new InvalidDataException("Unterminated Lua table");
            if (text[position] == '}')
            {
                position++;
                return table;
            }
            bool named = false;
            if (text[position] == '[')
            {
                position++;
                Skip();
                var key = ParseValue();
                if (key is not string keyText) throw new InvalidDataException("Lua table key must be a string near: " + Near());
                Expect(']');
                Expect('=');
                Skip();
                table.Named[keyText] = ParseValue();
                named = true;
            }
            else if (IsIdentStart(text[position]))
            {
                int saved = position;
                string name = ReadIdentifier();
                Skip();
                if (!AtEnd && text[position] == '=')
                {
                    position++;
                    Skip();
                    table.Named[name] = ParseValue();
                    named = true;
                }
                else
                {
                    position = saved;
                }
            }
            if (!named) table.Items.Add(ParseValue());
            Skip();
            if (!AtEnd && (text[position] == ',' || text[position] == ';'))
            {
                position++;
                continue;
            }
            Skip();
            if (AtEnd || text[position] != '}') throw new InvalidDataException("Expected ',' or '}' in Lua table near: " + Near());
        }
    }
    string ParseString()
    {
        char quote = text[position++];
        var builder = new StringBuilder();
        while (position < text.Length)
        {
            char current = text[position++];
            if (current == quote) return builder.ToString();
            if (current != '\\')
            {
                builder.Append(current);
                continue;
            }
            if (AtEnd) throw new InvalidDataException("Unterminated Lua string escape");
            char escaped = text[position++];
            builder.Append(escaped switch
            {
                'n' => '\n',
                'r' => '\r',
                't' => '\t',
                '\\' => '\\',
                '\'' => '\'',
                '"' => '"',
                _ => escaped
            });
        }
        throw new InvalidDataException("Unterminated Lua string");
    }
    object ParseNumber()
    {
        int start = position;
        if (text[position] == '-') position++;
        while (position < text.Length && (char.IsDigit(text[position]) || text[position] == '.')) position++;
        string token = text[start..position];
        if (!double.TryParse(token, NumberStyles.Float, CultureInfo.InvariantCulture, out var number))
            throw new InvalidDataException("Invalid Lua number: " + token);
        return number;
    }
}
