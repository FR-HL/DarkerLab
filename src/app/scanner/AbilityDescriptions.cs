using System.Globalization;
using System.Text.RegularExpressions;
using CUE4Parse.FileProvider;
using CUE4Parse.UE4.Assets.Objects;
using CUE4Parse.UE4.Assets.Objects.Properties;

sealed class AbilityDescriptions(DefaultFileProvider provider)
{
    const string EffectArray = "DCGameplayEffectDataAssetArray";
    static readonly Regex Tags = new(@"<([\w.]+)([^<>]*)>([^<>]*)</>", RegexOptions.CultureInvariant);
    static readonly Regex Indexes = new(@"\[(\d+)\]", RegexOptions.CultureInvariant);
    static readonly Regex Type = new("\\bType=\"([^\"]+)\"");
    static readonly Regex Format = new("\\bFormat=\"([^\"]+)\"");
    readonly Dictionary<string, Dictionary<string, FPropertyTag>> assets = new(StringComparer.OrdinalIgnoreCase);

    public string Read(string reference)
    {
        var fields = Fields(reference);
        if (fields?.GetValueOrDefault("DescriptionFormatTextId")?.Tag is not TextProperty { Value.Text: { } text }) return "";
        text = Tags.Replace(text, m => RenderTag(fields, m.Groups[1].Value, m.Groups[2].Value, m.Groups[3].Value));
        return Regex.Replace(text, @"\[(\d+|x)\]", m => m.Groups[1].Value == "x" ? "?" : m.Groups[1].Value).Trim();
    }

    string RenderTag(Dictionary<string, FPropertyTag> fields, string tag, string attributes, string content)
    {
        string array = tag switch
        {
            "Constant" => "ConstantDataAssetArray", "Skill" => "SkillDataAssetArray", "Perk" => "PerkDataAssetArray",
            "GEMod" => "GEModifierDataAssetArray", "MovementMod" => "MovementModifierDataAssetArray",
            "ParameterMod" => "AbilityParameterModifierDataAssetArray", "MeleeAttack" => "MeleeAttackDataAssetArray",
            _ => EffectArray
        };
        string field = Type.Match(attributes).Groups[1].Value;
        if (field.Length == 0 || tag == "Constant") field = tag.Replace(".", "");
        string format = Format.Match(attributes).Groups[1].Value;
        bool percent = content.Contains('%');
        if (fields.GetValueOrDefault(array)?.Tag is ArrayProperty { Value.Properties: { } references })
        {
            content = Indexes.Replace(content, m =>
            {
                int index = int.Parse(m.Groups[1].Value, CultureInfo.InvariantCulture);
                double? value = index < references.Count ? Number(Fields(references[index]?.ToString() ?? ""), field) : null;
                // Some translated templates point to the wrong entry; only use an unambiguous field in the same array.
                if (value is null && array == EffectArray)
                {
                    foreach (var reference in references)
                    {
                        var candidate = Number(Fields(reference?.ToString() ?? ""), field);
                        if (candidate is null) continue;
                        if (value is not null) { value = null; break; }
                        value = candidate;
                    }
                }
                if (value is not double n) return "?";
                n = format switch
                {
                    "FromMeter" => n / 100,
                    "FromThousand" => n / (percent ? 10 : 1000),
                    "FromOne" when percent => (n - 1) * 100,
                    "AbsFromOne" when percent => Math.Abs(n - 1) * 100,
                    "FromZero" when percent => n * 100,
                    "AbsFromZero" when percent => Math.Abs(n) * 100,
                    _ when tag == "Duration" => n / 1000,
                    _ when field is "Range" or "AreaRadius" => n / 100,
                    _ when percent && array == EffectArray => Math.Abs(n) / 10,
                    _ => n
                };
                return n.ToString("0.####", CultureInfo.InvariantCulture);
            });
        }
        else content = Indexes.Replace(content, "?");

        if (!content.Contains('_') && !content.Contains('#')) return content;
        string key = tag.Replace('.', '_');
        var label = provider.Internationalization.SafeGet("DC", "Text_Code_DCDataBlueprintLibrary_Data_SetByCaller_" + key);
        if (label.Length == 0) label = provider.Internationalization.SafeGet("DC", "Text_Code_DCDataBlueprintLibrary_Attribute_" + key);
        return Regex.Replace(content, @"[ \t]*[_#]", m => label.Length == 0 ? "" : (m.Index > 0 && (char.IsAsciiLetterOrDigit(content[m.Index - 1]) || content[m.Index - 1] == '%') ? " " : "") + label);
    }

    Dictionary<string, FPropertyTag>? Fields(string reference)
    {
        string path = Scanner.Package(reference);
        if (!path.StartsWith("/Game/", StringComparison.Ordinal)) return null;
        if (!assets.TryGetValue(path, out var fields))
        {
            fields = new(StringComparer.OrdinalIgnoreCase);
            if (provider.TryLoadPackage(path, out var package))
                foreach (var export in package.GetExports())
                    foreach (var property in export.Properties)
                        fields.TryAdd(property.Name.ToString(), property);
            assets.Add(path, fields);
        }
        return fields;
    }

    static double? Number(Dictionary<string, FPropertyTag>? fields, string field)
    {
        if (fields is null) return null;
        double? Get(string name) => double.TryParse(Scanner.Format(fields.GetValueOrDefault(name)?.Tag).ToString(), NumberStyles.Float, CultureInfo.InvariantCulture, out double n) ? n : null;
        return field switch
        {
            "Constant" => Get("FloatValue") ?? Get("Int32Value") ?? Get("Int64Value"),
            "AreaRadius" => Get("Radius"),
            "AllAttributes" => Get("StrengthBase"), "AllAttributesMod" => Get("StrengthMod"),
            "PhysicalDamageWeaponPrimary" or "PhysicalDamageWeaponSecondary" => Get(field) ?? Get("PhysicalDamageWeapon"),
            "MagicalDamageWeaponPrimary" or "MagicalDamageWeaponSecondary" => Get(field) ?? Get("MagicalDamageWeapon"),
            "MagicalHealBase" => Get(field) ?? Get("MagicalHealingReceiveMod"),
            "PhysicalHealBase" => Get(field) ?? Get("PhysicalHealingReceiveMod"),
            _ => Get(field)
        };
    }
}
