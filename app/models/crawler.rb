# Whether a request comes from a crawler, link preview or script rather than a person, judged from its user agent
# alone, with the same patterns as jane-berlin's VisitorKind (anything it doesn't call "human"). A bot pretending to
# be a plain browser can't be told apart this way, but most of the traffic that matters names itself: in the three
# days to 27 December 2026 more than half of the year-page visits were RiverBot, GPTBot, Meta's meta-externalagent,
# ExaSearchBot and MJ12bot. Their visits triggered Steam syncs and AI recommendations for the players they opened.
module Crawler
  LINK_PREVIEW = /facebookexternalhit|facebookcatalog|Twitterbot|Slackbot|Slack-ImgProxy|Discordbot|TelegramBot|WhatsApp|LinkedInBot|SkypeUriPreview|redditbot|Embedly|Iframely|vkShare|Mastodon|Bluesky|Cardyb|preview/i
  AUTOMATED = /HeadlessChrome|PhantomJS|Puppeteer|Playwright|Lighthouse|PTST|\Acurl|Wget|python|Go-http-client|axios|node-fetch|undici|okhttp|\AJava\/|libwww|Scrapy|httpx|aiohttp/i
  # Apple's link-preview fetcher (iMessage and friends) sends the same years-old Safari user agent every time.
  APPLE_PREVIEW = /(iPhone OS 13_2_3|Mac OS X 10_15_1\)).*Version\/13\.0\.3/
  # Named crawlers that don't say "bot" (Meta's), then anything that does.
  CRAWLER = /meta-externalagent|meta-webindexer|Google-InspectionTool|Google-Extended|ChatGPT-User|Claude-User|Bytespider|bot|crawl|spider|slurp|archiver/i
  # Phones whose model name happens to contain "bot" (CUBOT).
  NOT_A_CRAWLER = /CUBOT/i

  def self.match?(user_agent)
    return true if user_agent.blank?
    return true if [ LINK_PREVIEW, APPLE_PREVIEW, AUTOMATED ].any? { user_agent.match?(_1) }

    user_agent.match?(CRAWLER) && !user_agent.match?(NOT_A_CRAWLER)
  end
end
