using System.IO.Compression;
using System.Text;
using System.Text.Json;

static class PortraitThumbnails
{
    public static int Build(string workspace)
    {
        string root = Path.GetFullPath(workspace);
        using var config = JsonDocument.Parse(File.ReadAllText(Path.Combine(root, "src/build/config/software.json")));
        string source = Path.Combine(root, config.RootElement.GetProperty("media").GetProperty("monsterPortraits").GetString()!);
        string output = Path.Combine(root, config.RootElement.GetProperty("media").GetProperty("monsterThumbnails").GetString()!);
        bool packed = File.Exists(source) && Path.GetExtension(source).Equals(".zip", StringComparison.OrdinalIgnoreCase);
        using var archive = packed ? ZipFile.OpenRead(source) : null;
        byte[] Read(string name)
        {
            if (archive is not null)
            {
                var entry = archive.GetEntry(name) ?? throw new InvalidDataException("Portrait archive entry missing: " + name);
                using var input = entry.Open();
                using var memory = new MemoryStream();
                input.CopyTo(memory);
                return memory.ToArray();
            }
            return File.ReadAllBytes(Path.Combine(source, name));
        }
        IEnumerable<(string Name, byte[] Bytes)> Images()
        {
            if (archive is not null)
            {
                foreach (var entry in archive.Entries)
                {
                    if (string.IsNullOrEmpty(entry.Name) || !entry.Name.EndsWith(".webp", StringComparison.OrdinalIgnoreCase)) continue;
                    using var input = entry.Open();
                    using var memory = new MemoryStream();
                    input.CopyTo(memory);
                    yield return (entry.Name, memory.ToArray());
                }
                yield break;
            }
            foreach (var file in Directory.EnumerateFiles(source, "*.webp"))
                yield return (Path.GetFileName(file), File.ReadAllBytes(file));
        }
        using var aliases = JsonDocument.Parse(Encoding.UTF8.GetString(Read("aliases.json")));
        if (Directory.Exists(output)) Directory.Delete(output, true);
        Directory.CreateDirectory(output);
        var count = 0;
        foreach (var (name, bytes) in Images())
        {
            if (Path.GetFileName(name) != name) throw new InvalidDataException("Invalid portrait filename: " + name);
            File.WriteAllBytes(Path.Combine(output, name), bytes);
            count++;
        }
        File.WriteAllText(Path.Combine(output, "manifest.json"), JsonSerializer.Serialize(new { schema = 1, count, aliases = aliases.RootElement.GetProperty("aliases") }));
        Console.WriteLine($"Monster portraits prepared: {count}");
        return 0;
    }
}
