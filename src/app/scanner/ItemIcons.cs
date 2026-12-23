using System.Text.RegularExpressions;
using CUE4Parse.FileProvider;
using CUE4Parse.UE4.Assets.Exports.Texture;
using CUE4Parse_Conversion.Textures;
using SkiaSharp;

sealed class ItemIcons
{
    readonly DefaultFileProvider provider;
    readonly string root, relativeDirectory;
    readonly Dictionary<string, string> textureFiles = new(StringComparer.Ordinal);
    readonly Dictionary<string, string> textureErrors = new(StringComparer.Ordinal);
    readonly Dictionary<(string Art, string Field), string> artTextures = new();
    public Dictionary<string, string> Paths { get; } = new(StringComparer.Ordinal);
    public Dictionary<string, string> Errors { get; } = new(StringComparer.Ordinal);
    public ItemIcons(DefaultFileProvider provider, string root, string fingerprint)
    {
        this.provider = provider; this.root = root;
        relativeDirectory = "runtime/offline/item-icons/" + fingerprint;
        TextureDecoder.UseAssetRipperTextureDecoder = true;
    }
    public void Add(string id, Dictionary<string, object> asset, string iconProperty = "ItemIconTexture")
    {
        string reference = "";
        try
        {
            string art = Reference(asset.GetValueOrDefault("ArtData")?.ToString() ?? "");
            if (art.Length == 0) { Errors[id] = "Original asset has no ArtData reference"; return; }
            var key = (art, iconProperty);
            if (!artTextures.TryGetValue(key, out reference!))
            {
                var field = provider.LoadPackage(Package(art)).GetExports().SelectMany(o => o.Properties).FirstOrDefault(p => p.Name.ToString() == iconProperty);
                reference = field is null ? "" : Reference(field.Tag?.ToString() ?? "");
                artTextures.Add(key, reference);
            }
            if (reference.Length == 0) { Errors[id] = "Original ArtData has no " + iconProperty; return; }
            if (textureErrors.TryGetValue(reference, out var error)) { Errors[id] = error; return; }
            if (!textureFiles.TryGetValue(reference, out var relative))
            {
                string relativeName = textureFiles.Count.ToString();
                relative = relativeDirectory + "/" + relativeName + ".png";
                string destination = Path.Combine(root, relative);
                var texture = provider.LoadPackageObject<UTexture2D>(reference);
                var decoded = texture.Decode(256) ?? throw new InvalidDataException("Original icon texture has no decodable mip: " + reference);
                using var bitmap = decoded.ToSkBitmap();
                if (bitmap.Width <= 0 || bitmap.Height <= 0) throw new InvalidDataException("Decoded icon dimensions are invalid");
                int width = bitmap.Width, height = bitmap.Height;
                using var resized = Math.Max(width, height) > 256 ? bitmap.Resize(new SKImageInfo(Math.Max(1, width * 256 / Math.Max(width, height)), Math.Max(1, height * 256 / Math.Max(width, height))), SKFilterQuality.Medium) : null;
                using var bytes = (resized ?? bitmap).Encode(SKEncodedImageFormat.Png, 100) ?? throw new InvalidDataException("Could not encode local icon: " + reference);
                Directory.CreateDirectory(Path.GetDirectoryName(destination)!);
                string stage = destination + ".tmp";
                try { using (var stream = File.Create(stage)) bytes.SaveTo(stream); File.Move(stage, destination, true); }
                finally { if (File.Exists(stage)) File.Delete(stage); }


                textureFiles.Add(reference, relative);
            }
            Paths.Add(id, relative);
        }
        catch (Exception error)
        {
            Errors[id] = error.GetType().Name + ": " + error.Message;
            if (!string.IsNullOrEmpty(reference)) textureErrors[reference] = Errors[id];
        }
    }
    static string Reference(string value)
    {
        var quoted = Regex.Match(value, "'([^']+)'");
        if (quoted.Success) value = quoted.Groups[1].Value;
        value = Regex.Replace(value, @" \([^)]*\)$", "");
        return value.StartsWith("/Game/", StringComparison.Ordinal) ? value : "";
    }
    static string Package(string value) { int dot = value.LastIndexOf('.'); return dot > value.LastIndexOf('/') ? value[..dot] : value; }
}
