module NewsHelper
  # The same renderer as Achievement ChainZ's news, so a post reads the
  # same on both: tables, fenced code, autolinks, hard line breaks;
  # no_intra_emphasis keeps names_with_underscores from turning italic.
  # sanitize strips any raw HTML the markdown would let through.
  MARKDOWN = Redcarpet::Markdown.new(
    Redcarpet::Render::HTML.new(hard_wrap: true),
    autolink: true, fenced_code_blocks: true, strikethrough: true, tables: true, no_intra_emphasis: true
  )

  # How much of a post the news list shows before offering "Continue reading".
  PREVIEW_CHARS = 280

  # Rails' sanitizer drops table tags by default, which would leave a markdown
  # table as run-together text.
  ALLOWED_TAGS = (Rails::HTML5::SafeListSanitizer.allowed_tags.to_a + %w[table thead tbody tr th td]).freeze

  def render_news_body(body)
    sanitize(MARKDOWN.render(body.to_s), tags: ALLOWED_TAGS)
  end

  # A post for the news list: rendered like the post itself, but with links as
  # plain text and no images, and only whole paragraphs/lists up to roughly
  # +limit+ characters. Returns [html, truncated].
  def news_preview(body, limit: PREVIEW_CHARS)
    fragment = Nokogiri::HTML5.fragment(render_news_body(body))
    fragment.css("img").each(&:remove)
    fragment.css("a").each { |link| link.replace(link.children) }
    blocks = fragment.children.reject { |node| node.text.strip.empty? }

    kept = []
    length = 0
    blocks.each do |block|
      break if length >= limit

      kept << block
      length += block.text.length
    end

    # The html came out of sanitize above, so it's safe to hand back as is.
    [ kept.map(&:to_html).join("\n").html_safe, kept.size < blocks.size ]
  end
end
