using System.IO.Compression;
using SkiaSharp;

static class WebArt
{
    public static int Build(string root)
    {
        root = Path.GetFullPath(root);
        var directory = Path.Combine(root, "src/app/launcher/webview/assets/build2/img");
        var archivePath = directory + ".zip";
        var output = Path.Combine(root, "src/build/output/web-art");
        bool packed = File.Exists(archivePath);
        if (!packed && !Directory.Exists(directory)) throw new DirectoryNotFoundException("Web art is missing: " + directory);
        if (Directory.Exists(output)) Directory.Delete(output, true);
        Directory.CreateDirectory(output);
        using var archive = packed ? ZipFile.OpenRead(archivePath) : null;
        IEnumerable<(string Name, byte[] Bytes)> Entries()
        {
            if (archive is not null)
            {
                foreach (var entry in archive.Entries)
                {
                    if (string.IsNullOrEmpty(entry.Name)) continue;
                    using var input = entry.Open();
                    using var memory = new MemoryStream();
                    input.CopyTo(memory);
                    yield return (entry.Name, memory.ToArray());
                }
                yield break;
            }
            foreach (var file in Directory.EnumerateFiles(directory))
                yield return (Path.GetFileName(file), File.ReadAllBytes(file));
        }
        foreach (var (name, bytes) in Entries())
        {
            if (Path.GetExtension(name).Equals(".svg", StringComparison.OrdinalIgnoreCase))
            {
                File.WriteAllBytes(Path.Combine(output, name), bytes);
                continue;
            }
            using var input = new MemoryStream(bytes);
            using var bitmap = SKBitmap.Decode(input) ?? throw new InvalidDataException("Unreadable web art: " + name);
            using var image = SKImage.FromBitmap(bitmap);
            using var data = image.Encode(SKEncodedImageFormat.Webp, 82);
            using var stream = File.Create(Path.Combine(output, Path.ChangeExtension(name, ".webp")));
            data.SaveTo(stream);
        }
        Console.WriteLine("Web art prepared: " + output);
        return 0;
    }
}
