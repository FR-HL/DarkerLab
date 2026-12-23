using System.Text.Json;
using SkiaSharp;

static class IconThumbnails
{
    const int Quality = 80;

    public static int Build(string root)
    {
        root = Path.GetFullPath(root);
        var registry = JsonDocument.Parse(File.ReadAllText(Path.Combine(root, "src/mod/adapt/game.json"))).RootElement;
        var build = registry.GetProperty("active").GetProperty("gameVersion").GetString()!;
        var icons = Path.Combine(root, "src/build/cache/catalog/profiles", build, "scanner/runtime/offline/item-icons");
        var monsters = Path.Combine(root, "src/build/output/monster-thumbnails");
        if (!Directory.Exists(icons)) throw new DirectoryNotFoundException("Scanned item icons are missing: " + icons);
        if (!Directory.Exists(monsters)) throw new DirectoryNotFoundException("Monster portraits are missing: " + monsters);
        var output = Path.Combine(root, "src/build/output/icon-pack");
        if (Directory.Exists(output)) Directory.Delete(output, true);
        var itemOutput = Path.Combine(output, "item-icons");
        var monsterOutput = Path.Combine(output, "monster-thumbnails");
        Directory.CreateDirectory(itemOutput);
        Directory.CreateDirectory(monsterOutput);

        int itemCount = 0, monsterCount = 0;
        foreach (var file in Directory.EnumerateFiles(icons, "*.png", SearchOption.AllDirectories))
        {
            var relative = Path.GetRelativePath(icons, file);
            Convert(file, Path.Combine(itemOutput, Path.ChangeExtension(relative, ".webp")));
            itemCount++;
        }
        // Monster portraits are WebP at their original resolution; keep the
        // encoded bytes so the shipped art is not recompressed a second time.
        foreach (var file in Directory.EnumerateFiles(monsters, "*.webp", SearchOption.TopDirectoryOnly))
        {
            File.Copy(file, Path.Combine(monsterOutput, Path.GetFileName(file)), true);
            monsterCount++;
        }
        var manifest = Path.Combine(monsters, "manifest.json");
        if (File.Exists(manifest)) File.Copy(manifest, Path.Combine(monsterOutput, "manifest.json"), true);
        Console.WriteLine($"Icons prepared: {itemCount} item, {monsterCount} monster (original resolution)");
        return 0;
    }

    static void Convert(string source, string target)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(target)!);
        using var bitmap = SKBitmap.Decode(source) ?? throw new InvalidDataException("Unreadable icon: " + source);
        using var image = SKImage.FromBitmap(bitmap);
        using var data = image.Encode(SKEncodedImageFormat.Webp, Quality) ?? throw new InvalidDataException("Could not encode icon: " + source);
        using var stream = File.Create(target);
        data.SaveTo(stream);
    }
}
