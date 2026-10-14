module NewsHelper
  # The same renderer as Achievement ChainZ's news, so a post reads the
  # same on both: tables, fenced code, autolinks, hard line breaks;
  # no_intra_emphasis keeps names_with_underscores from turning italic.
  # sanitize strips any raw HTML the markdown would let through.
  MARKDOWN = Redcarpet::Markdown.new(
    Redcarpet::Render::HTML.new(hard_wrap: true),
    autolink: true, fenced_code_blocks: true, strikethrough: true, tables: true, no_intra_emphasis: true
  )

  def render_news_body(body)
    sanitize(MARKDOWN.render(body.to_s))
  end
end
