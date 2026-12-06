// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using System.Net;
using System.Text.Json;

namespace LocalPress.Core;

/// One recording on one release, as MusicBrainz lists it.
public sealed record CatalogHit(string Id, Dictionary<Field, string> Tags, Guid? ReleaseId, string Country)
{
    public string Value(Field field) => Tags.GetValueOrDefault(field, "");
    public string TitleText => Value(Field.Title);
    public string ArtistText => Value(Field.Artist);
    public string AlbumText => Tags.TryGetValue(Field.Album, out var album) ? album : "—";
    public string YearText => Value(Field.Date);
}

/// How applying a match would change one tag.
public enum ChangeKind { Changed, Same, Missing, Skipped }
public sealed record CatalogChange(Field Field, string Current, string? New, ChangeKind Kind);

/// MusicBrainz recording search and Cover Art Archive images, as in the Mac app.
public static class Catalog
{
    public static readonly Field[] Importable = [Field.Title, Field.Artist, Field.Album, Field.AlbumArtist, Field.Date];

    /// Waits between attempts when MusicBrainz is throttling (about 11 seconds in all).
    public static readonly double[] RetryDelays = [1, 2, 3, 5];

    static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(20) };

    /// MusicBrainz asks clients to identify themselves.
    public static string UserAgent(string version, string? homepage = null) =>
        string.IsNullOrEmpty(homepage) ? $"LocalPress/{version} (Windows music metadata editor)" : $"LocalPress/{version} ( {homepage} )";

    public static Uri SearchUri(string title, string artist)
    {
        static string Quote(string value) => "\"" + value.Replace("\\", "\\\\").Replace("\"", "\\\"") + "\"";
        var query = "recording:" + Quote(title.Trim()) + (artist.Trim().Length == 0 ? "" : " AND artist:" + Quote(artist.Trim()));
        return new Uri("https://musicbrainz.org/ws/2/recording/?query=" + Uri.EscapeDataString(query) + "&fmt=json&limit=12");
    }

    public static Uri CoverUri(Guid release, int size) =>
        new($"https://coverartarchive.org/release/{release.ToString().ToLowerInvariant()}/front-{size}");

    public static List<CatalogHit> Hits(string json)
    {
        using var document = JsonDocument.Parse(json);
        if (!document.RootElement.TryGetProperty("recordings", out var recordings) || recordings.ValueKind != JsonValueKind.Array)
            throw new PressException("Unexpected catalog response.");
        static string Str(JsonElement e, string name) => e.ValueKind == JsonValueKind.Object && e.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString()! : "";
        static string Artist(JsonElement e)
        {
            if (e.ValueKind != JsonValueKind.Object || !e.TryGetProperty("artist-credit", out var credits) || credits.ValueKind != JsonValueKind.Array) return "";
            return string.Concat(credits.EnumerateArray().Select(c =>
            {
                var name = Str(c, "name");
                if (name.Length == 0 && c.TryGetProperty("artist", out var a)) name = Str(a, "name");
                return name + Str(c, "joinphrase");
            }));
        }
        var rows = new List<CatalogHit>();
        foreach (var record in recordings.EnumerateArray())
        {
            var title = Str(record, "title");
            var id = Str(record, "id");
            if (title.Length == 0 || id.Length == 0) continue;
            var releases = record.TryGetProperty("releases", out var list) && list.ValueKind == JsonValueKind.Array ? list.EnumerateArray().ToList() : [];
            foreach (var release in releases.Count == 0 ? [default] : releases)
            {
                Guid? rid = Guid.TryParse(Str(release, "id"), out var g) ? g : null;
                var tags = new Dictionary<Field, string>
                {
                    [Field.Title] = title, [Field.Artist] = Artist(record), [Field.AlbumArtist] = Artist(release),
                    [Field.Album] = Str(release, "title"), [Field.Date] = Formatting.YearOf(Str(release, "date")) ?? "",
                };
                rows.Add(new CatalogHit(id + rid, tags.Where(t => t.Value.Length > 0).ToDictionary(), rid, Str(release, "country")));
            }
        }
        return rows.DistinctBy(r => r.Id).ToList();
    }

    public static List<CatalogChange> Changes(IReadOnlyDictionary<Field, string> current, CatalogHit hit, IReadOnlySet<Field> fields) =>
        Importable.Select(field =>
        {
            var now = current.GetValueOrDefault(field, "");
            var next = hit.Tags.GetValueOrDefault(field);
            var kind = !fields.Contains(field) ? ChangeKind.Skipped : next is null ? ChangeKind.Missing : next == now ? ChangeKind.Same : ChangeKind.Changed;
            return new CatalogChange(field, now, next, kind);
        }).ToList();

    public static string Message(int status) => status switch
    {
        503 or 429 => "MusicBrainz is busy right now. Wait a moment and search again.",
        404 => "MusicBrainz couldn’t find that item.",
        >= 500 and <= 599 => $"MusicBrainz is having problems (error {status}). Try again later.",
        _ => $"MusicBrainz returned an unexpected response (error {status}).",
    };

    /// GET with MusicBrainz's etiquette: a descriptive User-Agent, and backing off when it answers 503 or 429.
    public static async Task<byte[]> Fetch(Uri uri, string userAgent, Action<int>? onRetry = null, CancellationToken cancel = default)
    {
        for (var attempt = 0; ; attempt++)
        {
            using var request = new HttpRequestMessage(HttpMethod.Get, uri);
            request.Headers.TryAddWithoutValidation("User-Agent", userAgent);
            request.Headers.TryAddWithoutValidation("Accept", "application/json, image/*");
            using var response = await Http.SendAsync(request, cancel);
            var status = (int)response.StatusCode;
            if (response.StatusCode == HttpStatusCode.OK) return await response.Content.ReadAsByteArrayAsync(cancel);
            if (status is not (503 or 429) || attempt >= RetryDelays.Length) throw new PressException(Message(status));
            var asked = response.Headers.RetryAfter?.Delta?.TotalSeconds ?? 0;
            onRetry?.Invoke(attempt + 1);
            await Task.Delay(TimeSpan.FromSeconds(Math.Min(8, Math.Max(RetryDelays[attempt], asked))), cancel);
        }
    }

    public static async Task<List<CatalogHit>> Search(string title, string artist, string userAgent, Action<int>? onRetry = null, CancellationToken cancel = default) =>
        Hits(System.Text.Encoding.UTF8.GetString(await Fetch(SearchUri(title, artist), userAgent, onRetry, cancel)));
}
