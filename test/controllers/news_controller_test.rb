require "test_helper"

class NewsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @older = NewsPost.create!(title: "EU4 Strength Score launched", body: "A little while back I launched **EU4 Strength Score**.",
                              published_at: Time.utc(2026, 9, 6, 7, 0))
    @newer = NewsPost.create!(title: "New sibling app: Victoria 3 Tech Tree", body: "See [Vic3 Tech Tree](https://vic3tech.jane.berlin/).",
                              published_at: Time.utc(2026, 9, 29, 12, 0))
    @draft = NewsPost.create!(title: "Not out yet", body: "Draft", published_at: nil)
  end

  test "lists published posts newest first with their dates, not drafts" do
    get news_index_path

    assert_response :success
    assert_operator response.body.index(@newer.title), :<, response.body.index(@older.title)
    assert_match "September 29, 2026", response.body
    assert_match "September 6, 2026", response.body
    assert_no_match "Not out yet", response.body
    assert_match "What's new with Victoria 3 Achievement Score and its sibling apps.", response.body
  end

  test "the list shows posts rendered, with links as plain text, no images and no markdown source" do
    post = NewsPost.create!(title: "Long one", published_at: 1.minute.ago, body: <<~MD)
      <img src="https://example.com/banner.png" alt="">

      A **bold** start with [a link](https://example.com/page) in it.

      #{"Second paragraph. " * 20}

      Third paragraph, past the limit.
    MD

    get news_index_path

    assert_select "article .news-body strong", text: "bold"
    assert_select "article .news-body a", 0
    assert_select "article .news-body img", 0
    assert_no_match "https://example.com/page", response.body
    assert_no_match "Third paragraph", response.body
    assert_select "article a[href='#{news_path(post)}']", text: "Continue reading"
    assert_select "article a[href='#{news_path(@newer)}']", text: "Continue reading", count: 0
  end

  test "a post keeps its markdown tables, and scripts still go" do
    post = NewsPost.create!(title: "Table", published_at: 1.minute.ago, body: "| a | b |\n| --- | --- |\n| 1 | 2 |\n\n<script>alert(1)</script>")

    get news_path(post)

    assert_select ".news-body table td", text: "2"
    assert_select ".news-body script", 0
  end

  test "shows a post's markdown rendered, and 404s for a draft" do
    get news_path(@newer)
    assert_response :success
    assert_select ".news-body a[href='https://vic3tech.jane.berlin/']", text: "Vic3 Tech Tree"

    get news_path(@draft)
    assert_response :not_found
  end

  test "red dot until the newest post has been seen; older posts never count" do
    get root_path
    assert_select "a[href='#{news_index_path}'] span[title='New post']"

    get news_path(@older)
    get root_path
    assert_select "a[href='#{news_index_path}'] span[title='New post']", 1, "reading an older post doesn't clear it"

    get news_path(@newer)
    get root_path
    assert_select "a[href='#{news_index_path}'] span[title='New post']", 0

    newest = NewsPost.create!(title: "Another update", body: "More", published_at: 1.minute.ago)
    get root_path
    assert_select "a[href='#{news_index_path}'] span[title='New post']", 1, "a newer post brings the dot back"

    get news_index_path
    assert_select "a[href='#{news_index_path}'] span[title='New post']", 0, "the news list itself counts as reading it"
    assert_equal newest.id.to_s, cookies[:paradox_news_seen]
  end

  test "no red dot when there's no news at all" do
    NewsPost.delete_all
    get root_path
    assert_select "a[href='#{news_index_path}']"
    assert_select "span[title='New post']", 0
  end
end
