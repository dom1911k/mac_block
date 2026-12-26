import Foundation

/// The site and app lists that come with Intent Mode. Personal ones are added on "My page" and stay on the Mac.
/// Changing a list here counts as a rule change: stricter at once, looser after 24 hours while lock-down is on.
public struct Place: Equatable {
    public let name: String
    public let category: SiteCategory
    public let sites: [String]
    public let apps: [String]
    /// The name used in the rules, and the page that opens.
    public var id: String { sites.first ?? apps[0] }

    init(_ name: String, _ category: SiteCategory, _ sites: [String] = [], apps: [String] = []) {
        self.name = name; self.category = category; self.sites = sites; self.apps = apps
    }
    func has(site: String) -> Bool { sites.contains { site == $0 || site.hasSuffix("." + $0) } }
}

public enum SiteLists {
    /// Never behind a door. The aimless ones open for 5 minutes with an Exception.
    public static let closed: [Place] = [
        // Video, social media, forums
        Place("YouTube", .aimless, ["youtube.com", "youtu.be", "youtube-nocookie.com", "googlevideo.com", "ytimg.com"]),
        Place("Reddit", .aimless, ["reddit.com", "redd.it", "redditmedia.com", "redditstatic.com"]),
        Place("Discord", .aimless, ["discord.com", "discord.gg", "discordapp.com", "discordapp.net", "discord.media"],
              apps: ["com.hnc.Discord", "com.hnc.DiscordPTB", "com.hnc.DiscordCanary"]),
        Place("X", .aimless, ["x.com", "twitter.com", "twimg.com", "t.co"]),
        Place("Instagram", .aimless, ["instagram.com", "cdninstagram.com"]),
        Place("Threads", .aimless, ["threads.net", "threads.com"]),
        Place("Facebook", .aimless, ["facebook.com", "fbcdn.net", "fb.watch"]),
        Place("TikTok", .aimless, ["tiktok.com", "tiktokcdn.com", "tiktokv.com", "ttwstatic.com"]),
        Place("Snapchat", .aimless, ["snapchat.com"]),
        Place("Pinterest", .aimless, ["pinterest.com", "pinterest.de", "pinimg.com"]),
        Place("Tumblr", .aimless, ["tumblr.com"]),
        Place("Bluesky", .aimless, ["bsky.app", "bsky.social"]),
        Place("Mastodon", .aimless, ["mastodon.social"]),
        Place("9GAG", .aimless, ["9gag.com", "9cache.com"]),
        Place("Imgur", .aimless, ["imgur.com"]),
        Place("Weibo", .aimless, ["weibo.com", "weibo.cn"]),
        Place("Hacker News", .aimless, ["news.ycombinator.com"]),
        Place("ResetEra", .aimless, ["resetera.com"]),
        Place("NeoGAF", .aimless, ["neogaf.com"]),
        Place("4chan", .aimless, ["4chan.org", "4channel.org", "4cdn.org"]),
        Place("Lemmy", .aimless, ["lemmy.world"]),
        // Gaming news
        Place("IGN", .aimless, ["ign.com"]),
        Place("Kotaku", .aimless, ["kotaku.com"]),
        Place("Polygon", .aimless, ["polygon.com"]),
        Place("GameSpot", .aimless, ["gamespot.com"]),
        Place("Eurogamer", .aimless, ["eurogamer.net", "eurogamer.de"]),
        Place("PC Gamer", .aimless, ["pcgamer.com"]),
        Place("Rock Paper Shotgun", .aimless, ["rockpapershotgun.com"]),
        Place("GameStar", .aimless, ["gamestar.de"]),
        Place("GamePro", .aimless, ["gamepro.de"]),
        Place("4Players", .aimless, ["4players.de"]),
        Place("PC Games", .aimless, ["pcgames.de"]),
        Place("Nintendo Life", .aimless, ["nintendolife.com"]),
        Place("ntower", .aimless, ["ntower.de"]),
        Place("Push Square", .aimless, ["pushsquare.com"]),
        Place("play3.de", .aimless, ["play3.de"]),
        Place("JPGames", .aimless, ["jpgames.de"]),
        Place("Pure Xbox", .aimless, ["purexbox.com"]),
        Place("VGC", .aimless, ["videogameschronicle.com"]),
        Place("Gematsu", .aimless, ["gematsu.com"]),
        Place("Siliconera", .aimless, ["siliconera.com"]),
        Place("Metacritic", .aimless, ["metacritic.com"]),
        Place("OpenCritic", .aimless, ["opencritic.com"]),
        // Tech news
        Place("The Verge", .aimless, ["theverge.com"]),
        Place("Engadget", .aimless, ["engadget.com"]),
        Place("Ars Technica", .aimless, ["arstechnica.com"]),
        Place("TechCrunch", .aimless, ["techcrunch.com"]),
        Place("Wired", .aimless, ["wired.com"]),
        Place("Gizmodo", .aimless, ["gizmodo.com"]),
        Place("MacRumors", .aimless, ["macrumors.com"]),
        Place("9to5Mac", .aimless, ["9to5mac.com"]),
        Place("9to5Google", .aimless, ["9to5google.com"]),
        Place("Android Authority", .aimless, ["androidauthority.com"]),
        Place("Android Police", .aimless, ["androidpolice.com"]),
        Place("heise", .aimless, ["heise.de"]),
        Place("Golem", .aimless, ["golem.de"]),
        Place("ComputerBase", .aimless, ["computerbase.de"]),
        Place("WinFuture", .aimless, ["winfuture.de"]),
        Place("t3n", .aimless, ["t3n.de"]),
        // Other news
        Place("Apple News", .aimless, ["apple.news"], apps: ["com.apple.news"]),
        Place("Spiegel", .aimless, ["spiegel.de"]),
        Place("Bild", .aimless, ["bild.de"]),
        Place("Welt", .aimless, ["welt.de"]),
        Place("FAZ", .aimless, ["faz.net"]),
        Place("Süddeutsche Zeitung", .aimless, ["sueddeutsche.de"]),
        Place("Zeit", .aimless, ["zeit.de"]),
        Place("Focus", .aimless, ["focus.de"]),
        Place("Stern", .aimless, ["stern.de"]),
        Place("n-tv", .aimless, ["n-tv.de"]),
        Place("t-online", .aimless, ["t-online.de"]),
        Place("Tagesschau", .aimless, ["tagesschau.de"]),
        Place("CNN", .aimless, ["cnn.com"]),
        Place("BBC", .aimless, ["bbc.com", "bbc.co.uk"]),
        Place("The Guardian", .aimless, ["theguardian.com"]),
        Place("New York Times", .aimless, ["nytimes.com"]),
        // Share prices
        Place("Stocks", .aimless, apps: ["com.apple.stocks"]),
        Place("Yahoo Finance", .aimless, ["finance.yahoo.com"]),
        Place("TradingView", .aimless, ["tradingview.com"], apps: ["com.tradingview.tradingviewapp.desktop"]),
        Place("Investing.com", .aimless, ["investing.com"]),
        Place("finanzen.net", .aimless, ["finanzen.net"]),
        Place("onvista", .aimless, ["onvista.de"]),
        Place("wallstreet:online", .aimless, ["wallstreet-online.de"]),
        Place("MarketWatch", .aimless, ["marketwatch.com"]),
        Place("Bloomberg", .aimless, ["bloomberg.com"]),
        Place("CNBC", .aimless, ["cnbc.com"]),
        Place("Seeking Alpha", .aimless, ["seekingalpha.com"]),
        Place("Stocktwits", .aimless, ["stocktwits.com"]),
        Place("CoinMarketCap", .aimless, ["coinmarketcap.com"]),
        Place("CoinGecko", .aimless, ["coingecko.com"]),
        // Game stores and deal trackers
        Place("Steam", .aimless, ["steampowered.com", "steamcommunity.com", "steamstatic.com", "steamcontent.com"]),
        Place("Epic Games", .aimless, ["epicgames.com"]),
        Place("GOG", .aimless, ["gog.com"]),
        Place("PlayStation", .aimless, ["playstation.com"]),
        Place("Xbox", .aimless, ["xbox.com"]),
        Place("Nintendo", .aimless, ["nintendo.com", "nintendo.de"]),
        Place("Humble Bundle", .aimless, ["humblebundle.com"]),
        Place("itch.io", .aimless, ["itch.io"]),
        Place("Instant Gaming", .aimless, ["instant-gaming.com"]),
        Place("G2A", .aimless, ["g2a.com"]),
        Place("Eneba", .aimless, ["eneba.com"]),
        Place("Kinguin", .aimless, ["kinguin.net"]),
        Place("mydealz", .aimless, ["mydealz.de"]),
        Place("Pepper", .aimless, ["pepper.com"]),
        Place("Slickdeals", .aimless, ["slickdeals.net"]),
        Place("Deku Deals", .aimless, ["dekudeals.com"]),
        Place("IsThereAnyDeal", .aimless, ["isthereanydeal.com"]),
        Place("GG.deals", .aimless, ["gg.deals"]),
        Place("Browser games", .aimless, ["poki.com", "poki.de", "crazygames.com", "coolmathgames.com"]),
        // Video streaming
        Place("Netflix", .streaming, ["netflix.com", "nflxvideo.net", "nflximg.net", "nflxext.com", "nflxso.net"]),
        Place("Prime Video", .streaming, ["primevideo.com", "aiv-cdn.net", "pv-cdn.net"], apps: ["com.amazon.aiv.AIVApp"]),
        Place("Disney+", .streaming, ["disneyplus.com", "dssott.com", "disney-plus.net"]),
        Place("HBO Max", .streaming, ["hbomax.com", "max.com"]),
        Place("Apple TV", .streaming, ["tv.apple.com"], apps: ["com.apple.TV"]),
        Place("Crunchyroll", .streaming, ["crunchyroll.com"]),
        Place("Twitch", .streaming, ["twitch.tv", "ttvnw.net", "jtvnw.net"]),
        Place("Kick", .streaming, ["kick.com"]),
        Place("DAZN", .streaming, ["dazn.com"]),
        Place("WOW", .streaming, ["wowtv.de"]),
        Place("Joyn", .streaming, ["joyn.de"]),
        Place("RTL+", .streaming, ["plus.rtl.de"]),
        Place("ARD Mediathek", .streaming, ["ardmediathek.de"]),
        Place("ZDF", .streaming, ["zdf.de"]),
        Place("ARTE", .streaming, ["arte.tv"]),
        Place("Dailymotion", .streaming, ["dailymotion.com", "dmcdn.net"]),
        Place("Bilibili", .streaming, ["bilibili.com", "bilivideo.com", "hdslb.com"]),
        Place("Niconico", .streaming, ["nicovideo.jp"]),
        Place("Pluto TV", .streaming, ["pluto.tv"]),
        // Games: no door opens these
        Place("Games", .games, apps: ["com.valvesoftware.steam", "com.epicgames.EpicGamesLauncher", "com.gog.galaxy",
                                      "net.battle.app", "com.apple.games"]),
        // Doors with their own meter or window
        Place("Chess", .chess, ["chess.com", "chesscomfiles.com", "lichess.org", "lichess1.org"], apps: ["com.apple.Chess"]),
        Place("eBay", .marketplace, ["ebay.de", "ebay.com", "ebaystatic.com", "ebayimg.com", "ebaydesc.com"]),
        Place("Kleinanzeigen", .marketplace, ["kleinanzeigen.de", "classistatic.de"]),
        Place("Vinted", .marketplace, ["vinted.de", "vinted.com", "vinted.net"]),
        Place("willhaben", .marketplace, ["willhaben.at"]),
        Place("Goofish", .shopping, ["goofish.com", "mmstat.com", "alicdn.com", "tbcdn.cn", "taobaocdn.com"]),
        Place("Taobao", .shopping, ["taobao.com", "tmall.com"]),
        Place("Alibaba", .shopping, ["alibaba.com", "alibabausercontent.com"]),
        Place("Alipay", .shopping, ["alipay.com", "alipayobjects.com"]),
        Place("Superbuy", .shopping, ["superbuy.com"]),
        Place("Kleinanzeigen Enhanced", .shopping, ["kleinanzeigen-enhanced.de"]),
        // Ways around the lists: other name lookups, web proxies, page archives, other browsers, VPNs
        Place("Ways around", .bypass, [
            "4everproxy.com", "archive.is", "archive.li", "archive.md", "archive.ph", "archive.today", "archive.vn",
            "blockaway.net", "cloudflare-dns.com", "croxyproxy.com", "croxyproxy.rocks", "dns.adguard-dns.com",
            "dns.adguard.com", "dns.alidns.com", "dns.controld.com", "dns.google", "dns.mullvad.net", "dns.nextdns.io",
            "dns.quad9.net", "doh.cleanbrowsing.org", "doh.familyshield.opendns.com", "doh.libredns.gr", "doh.mullvad.net",
            "doh.opendns.com", "doh.pub", "freedns.controld.com", "hidester.com", "kproxy.com", "nextdns.io",
            "one.one.one.one", "proxyium.com", "proxysite.com", "translate.goog",
            // Apple's private relay looks names up elsewhere.
            "mask.icloud.com", "mask-h2.icloud.com",
        ], apps: [
            "com.apple.Safari", "com.apple.SafariTechnologyPreview", "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition",
            "org.mozilla.nightly", "com.brave.Browser", "com.microsoft.edgemac", "com.operasoftware.Opera",
            "com.operasoftware.OperaGX", "com.vivaldi.Vivaldi", "company.thebrowser.Browser", "company.thebrowser.dia",
            "app.zen-browser.zen", "org.chromium.Chromium", "com.google.Chrome.canary", "com.google.Chrome.beta",
            "com.google.Chrome.dev", "org.torproject.torbrowser", "com.kagi.kagimacOS", "com.duckduckgo.macos.browser",
            "com.openai.atlas", "ai.perplexity.comet",
            "com.wireguard.macos", "net.openvpn.connect.app", "com.nordvpn.macos", "ch.protonvpn.mac",
            "com.expressvpn.ExpressVPN", "com.tunnelbear.mac.TunnelBear", "io.tailscale.ipn.macos",
            "com.cloudflare.1dot1dot1dot1.macos",
        ]),
    ]

    /// What the fixed doors open.
    public static let doors: [Place] = [
        Place("Claude and coding", .claude, [
            "claude.ai", "claude.com", "claudeusercontent.com", "anthropic.com",
            "github.com", "githubusercontent.com", "githubassets.com",
            "chatgpt.com", "openai.com", "oaistatic.com", "oaiusercontent.com",
            "gemini.google.com", "aistudio.google.com", "notebooklm.google.com",
            "perplexity.ai", "copilot.microsoft.com", "deepseek.com", "mistral.ai", "grok.com", "x.ai", "poe.com",
        ], apps: ["com.anthropic.claudefordesktop", "com.openai.chat"]),
        Place("Mail, Docs and Sheets", .mail, [
            "mail.google.com", "calendar.google.com", "contacts.google.com", "tasks.google.com", "keep.google.com",
            "docs.google.com", "sheets.google.com", "slides.google.com", "drive.google.com",
        ], apps: ["com.apple.mail"]),
        Place("Japanese", .japanese, [
            "jpdb.io", "ankiweb.net", "ankiuser.net", "learnnatively.com", "jisho.org", "bunpro.jp", "wanikani.com",
            "italki.com", "preply.com", "cafetalk.com", "zoom.us", "meet.google.com",
        ], apps: ["us.zoom.xos"]),
    ]

    /// Programs that are allowed everywhere besides the ones that come with macOS.
    public static let tools = ["net.ankiweb.dtop", "net.ankiweb.launcher"]

    // MARK: names behind the scenes. Not places the owner visits, so changing them is a bug fix and applies at once.

    private static let googleSignIn = [
        "=accounts.google.com", "=accounts.google.de", "=accounts.youtube.com", "=myaccount.google.com", "=ssl.gstatic.com",
        "=www.gstatic.com", "=fonts.gstatic.com", "=fonts.googleapis.com", "=apis.google.com", "=oauth2.googleapis.com",
        "=ogs.google.com", "=lh3.googleusercontent.com",
    ]
    private static let googleDocs = [
        "googleusercontent.com", "clients6.google.com", "=content.googleapis.com", "=www.googleapis.com",
        "=drive.usercontent.google.com", "=chat.google.com", "=workspace.google.com", "=play.google.com",
    ]
    private static let captcha = ["=challenges.cloudflare.com", "hcaptcha.com", "=www.recaptcha.net", "=recaptcha.net"]
    private static let programming = [
        "npmjs.org", "npmjs.com", "nodejs.org", "pypi.org", "pythonhosted.org", "crates.io", "docs.rs",
        "developer.apple.com", "developer.android.com", "docs.python.org", "developer.mozilla.org", "swift.org",
        "stackoverflow.com", "sstatic.net",
    ]
    private static let appleUpdates = [
        "=swscan.apple.com", "=swdist.apple.com", "=swcdn.apple.com", "=gdmf.apple.com", "=mesu.apple.com",
        "=xp.apple.com", "=updates.cdn-apple.com", "=osrecovery.apple.com",
    ]

    /// Reachable all the time, also on the locked screen: the clock, updates and certificates of macOS,
    /// iCloud for the everyday tools, Apple Music, Anki's sync.
    static let always = DomainMatcher(entries: appleUpdates + CITest.names + [
        "=time.apple.com", "=ocsp.apple.com", "=ocsp2.apple.com", "=crl.apple.com", "=valid.apple.com",
        "icloud.com", "icloud-content.com", "apple-cloudkit.com", "push.apple.com", "gsa.apple.com", "=setup.icloud.com",
        "=appleid.apple.com", "=idmsa.apple.com", "=configuration.apple.com", "ls.apple.com",
        "music.apple.com", "itunes.apple.com", "mzstatic.com", "=weatherkit.apple.com", "=weather-data.apple.com",
        "=ankiweb.net", "=sync.ankiweb.net",
    ])

    static let maintenance = DomainMatcher(entries: [
        "apple.com", "cdn-apple.com", "aaplimg.com", "apple-dns.net", "itunes.com",
        // Intent Mode's own update
        "=api.github.com", "=github.com", "=objects.githubusercontent.com", "=release-assets.githubusercontent.com",
    ])

    private static let doorHelpers: [Door: DomainMatcher] = [
        .claude: DomainMatcher(entries: googleSignIn + captcha + programming + ["=www.googleapis.com", "clients6.google.com"]),
        .mail: DomainMatcher(entries: googleSignIn + googleDocs),
        .japanese: DomainMatcher(entries: googleSignIn + googleDocs + captcha),
        .book: DomainMatcher(entries: captcha),
        .reselling: DomainMatcher(entries: googleSignIn + googleDocs + captcha + [
            "=docs.google.com", "=sheets.google.com", "=drive.google.com", "paypal.com", "paypalobjects.com",
        ]),
        .chess: DomainMatcher(entries: googleSignIn + captcha),
    ]
    private static let webHelpers = DomainMatcher(entries: googleSignIn)

    static func helpers(_ door: Door) -> DomainMatcher { doorHelpers[door] ?? webHelpers }

    public static let chrome = "com.google.Chrome"
    /// Open in Maintenance, and with "I need this now".
    public static let maintenanceApps: Set<String> = ["com.apple.systempreferences", "com.apple.AppStore"]

    // MARK: into the shared rules

    /// The rules this version and "My page" ask for.
    public static func wanted(_ own: OwnPage) -> Rules {
        var r = Rules.defaults
        func entries(_ p: Place) -> [String] { (p.sites + p.apps).map { "\(p.category.rawValue):\($0)" } }
        var closed = Self.closed.flatMap(entries), places = doors.flatMap(entries), tools = Self.tools
        for (target, sites) in own.sites {
            switch target {
            case .closed: closed += sites.map { "aimless:\($0)" }
            case .chess: closed += sites.map { "chess:\($0)" }
            case .reselling: closed += sites.map { "shopping:\($0)" }
            case .everywhere: tools += sites.map { "site:\($0)" }
            case .claude, .mail, .japanese, .book: places += sites.map { "\(target.rawValue):\($0)" }
            }
        }
        tools += own.apps.map(\.id) + own.extensions.map { "extension:\($0.id)" }
        r[.closed] = .texts(Array(Set(closed)).sorted())
        r[.door_places] = .texts(Array(Set(places)).sorted())
        r[.tools] = .texts(Array(Set(tools)).sorted())
        return r
    }

    /// The place a site or app belongs to: "old.reddit.com" and "redd.it" are both "reddit.com".
    static func placeID(_ name: String, rules: Rules) -> String {
        if let p = closed.first(where: { $0.has(site: name) || $0.apps.contains(name) }) { return p.id }
        for entry in rules.list(.closed) where entry.hasPrefix("aimless:") {
            let site = entry.dropFirst("aimless:".count)
            if name == site || name.hasSuffix("." + site) { return String(site) }
        }
        return name
    }

    /// What an Exception can open: aimless places that have a site.
    public static func exceptionPlaces(_ own: OwnPage) -> [(id: String, name: String)] {
        closed.filter { ($0.category == .aimless || $0.category == .streaming) && !$0.sites.isEmpty }.map { ($0.id, $0.name) }
            + (own.sites[.closed] ?? []).map { ($0, $0) }
    }
}

/// GitHub's test Mac has to keep its own connection while Intent Mode runs on it. This exists only in builds
/// made with INTENTMODE_CI. The release workflow checks that a release doesn't contain it.
enum CITest {
    #if INTENTMODE_CI
    static let names = ["github.com", "githubusercontent.com", "githubassets.com", "githubapp.com", "windows.net",
                        "visualstudio.com", "azure.com", "msftauth.net", "=intentmode-ci-build.example"]
    #else
    static let names: [String] = []
    #endif
}
