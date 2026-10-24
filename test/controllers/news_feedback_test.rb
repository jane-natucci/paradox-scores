require "test_helper"

class NewsFeedbackTest < ActionDispatch::IntegrationTest
  setup do
    @post = NewsPost.create!(title: "EU5 news", body: "Hello", published_at: 1.day.ago)
    Sidekiq::Worker.clear_all
  end

  def page = get(news_path(@post))

  # --- what you see ---

  test "signed out: the like count, a sign-in prompt, comments to read, and no forms" do
    @post.likes.create!(steam_id: "1")
    @post.comments.create!(steam_id: "2", display_name: "Reader", body: "Nice one")

    page

    assert_response :success
    assert_select "#like-count", 0 # one like: a gold outline, no "1"
    assert_select "#feedback a.text-amber-300[href*='/steam/login'] svg" # the thumb leads to the sign-in
    assert_select "#feedback", text: /\d+ likes?/, count: 0
    assert_select "#feedback button", 0
    assert_select "#feedback a[href*='/steam/login']", text: /Sign in through Steam/
    assert_select ".news-comment", 1
    assert_select ".news-comment", text: /Reader.*Nice one/m
    assert_select "#feedback form", 0
  end

  test "signed in: like button, comment form and your name; the sign-in prompt is gone" do
    sign_in_through_steam(name: "Commenter")

    page

    assert_select "#feedback button[aria-label='Like this post']"
    assert_select "form#comment-form textarea"
    assert_select "#feedback", text: /Commenter/
    assert_select "#feedback a[href*='/steam/login']", 0
  end

  # --- likes ---

  test "liking needs sign-in; without it you're sent to Steam's sign-in, back to this post" do
    post news_like_path(@post)

    assert_redirected_to steam_login_path(return_to: news_path(@post))
    assert_equal 0, NewsLike.count
  end

  test "no likes: a plain thumb and no number; two or more: the number in a tag above the thumb, and in its label" do
    page
    assert_select "#feedback a.text-neutral-500[href*='/steam/login'] svg"
    assert_select "#feedback .text-amber-300", 0
    assert_select "#like-count", 0

    @post.likes.create!(steam_id: "1")
    @post.likes.create!(steam_id: "2")
    page
    assert_select "#feedback a.text-amber-300[aria-label=?]", "Sign in through Steam to like (2 likes)"
    assert_select "#like-count", text: "2"
  end

  test "a signed-in player's thumbs-up is counted once, pressing it again takes it back" do
    sign_in_through_steam

    post news_like_path(@post)
    assert_redirected_to news_path(@post, anchor: "feedback")
    assert_equal 1, @post.likes.count
    page
    assert_select "#feedback button[aria-pressed=true][aria-label='Remove your like']"
    assert_select "#like-count", 0

    post news_like_path(@post)
    assert_equal 0, @post.likes.count
  end

  test "two players each get one" do
    sign_in_through_steam(steam_id: "76500000000000001")
    post news_like_path(@post)
    sign_in_through_steam(steam_id: "76500000000000002")
    post news_like_path(@post)

    assert_equal 2, @post.likes.count
  end

  test "you can't like a draft" do
    draft = NewsPost.create!(title: "Draft", body: "x", published_at: nil)
    sign_in_through_steam

    post news_like_path(draft)

    assert_response :not_found
  end

  # --- comments ---

  test "commenting needs sign-in" do
    post news_comments_path(@post), params: { news_comment: { body: "hi" } }

    assert_redirected_to steam_login_path(return_to: news_path(@post))
    assert_equal 0, NewsComment.count
  end

  test "a signed-in player's comment is saved with their Steam name, shown in the page" do
    sign_in_through_steam(name: "Commenter")

    post news_comments_path(@post), params: { news_comment: { body: "  Great work!  " } }

    assert_redirected_to news_path(@post, anchor: "feedback")
    comment = NewsComment.sole
    assert_equal [ STEAM_ID, "Commenter", "Great work!" ], [ comment.steam_id, comment.display_name, comment.body ]
    page
    assert_select ".news-comment", text: /Commenter.*Great work!/m
  end

  test "comments are plain text: HTML is shown as typed, never run" do
    sign_in_through_steam
    post news_comments_path(@post), params: { news_comment: { body: "<script>alert(1)</script> <b>bold</b>\nsecond line" } }

    page

    assert_select ".news-comment script", 0
    assert_select ".news-comment b", 0
    assert_match "&lt;script&gt;alert(1)&lt;/script&gt;", response.body
    assert_select ".news-comment br", 1 # the newline
  end

  test "an empty or too long comment is refused with a message, and the draft isn't lost" do
    sign_in_through_steam

    post news_comments_path(@post), params: { news_comment: { body: "   " } }
    assert_redirected_to news_path(@post, anchor: "comment-form")
    assert_match(/can't be blank/, flash[:alert])

    long = "x" * (NewsComment::MAX_LENGTH + 1)
    post news_comments_path(@post), params: { news_comment: { body: long } }
    assert_match(/too long/, flash[:alert])
    follow_redirect!
    assert_select "textarea", text: /x{100}/
    assert_equal 0, NewsComment.count
  end

  test "one comment per player per 30 seconds" do
    sign_in_through_steam

    post news_comments_path(@post), params: { news_comment: { body: "first" } }
    post news_comments_path(@post), params: { news_comment: { body: "second, too soon" } }

    assert_equal [ "first" ], NewsComment.pluck(:body)
    assert_match(/wait a moment/, flash[:alert])

    travel 31.seconds do
      post news_comments_path(@post), params: { news_comment: { body: "later" } }
    end
    assert_equal [ "first", "later" ], NewsComment.order(:id).pluck(:body)
  end

  # --- deleting ---

  test "you can delete your own comment, but not someone else's" do
    mine = @post.comments.create!(steam_id: STEAM_ID, display_name: "Me", body: "mine")
    theirs = @post.comments.create!(steam_id: "76500000000000099", display_name: "Them", body: "theirs")
    sign_in_through_steam

    delete news_comment_path(@post, theirs)
    assert_equal "You can only delete your own comments.", flash[:alert]
    assert NewsComment.exists?(theirs.id)

    delete news_comment_path(@post, mine)
    assert_not NewsComment.exists?(mine.id)
  end

  test "the owner can delete anyone's comment, and sees a Delete button on all of them" do
    theirs = @post.comments.create!(steam_id: "76500000000000099", display_name: "Them", body: "rude")
    sign_in_through_steam(steam_id: OWNER_ID)

    page
    assert_select ".news-comment button", text: "Delete"

    delete news_comment_path(@post, theirs)
    assert_not NewsComment.exists?(theirs.id)
  end

  test "someone else's comment has no Delete button for an ordinary player" do
    @post.comments.create!(steam_id: "76500000000000099", display_name: "Them", body: "hi")
    sign_in_through_steam

    page

    assert_select ".news-comment button", text: "Delete", count: 0
  end

  test "deleting needs sign-in" do
    comment = @post.comments.create!(steam_id: "1", display_name: "A", body: "x")

    delete news_comment_path(@post, comment)

    assert NewsComment.exists?(comment.id)
  end

  # --- the phone notification ---

  test "a new comment or like queues a generic notification, never the text or the name" do
    sign_in_through_steam(name: "Secret Name")

    post news_comments_path(@post), params: { news_comment: { body: "a private thought" } }
    post news_like_path(@post)

    assert_equal [ [ "comment" ], [ "like" ] ], NotifyNewsActivityWorker.jobs.map { |job| job["args"] }
    sent = NotifyNewsActivityWorker::MESSAGES.values.flatten.join(" ")
    assert_no_match(/Secret Name|private thought|EU5 news/, sent)
  end

  test "taking a like back, or a refused comment, sends nothing" do
    sign_in_through_steam
    post news_like_path(@post)
    Sidekiq::Worker.clear_all
    post news_like_path(@post)
    post news_comments_path(@post), params: { news_comment: { body: "" } }

    assert_empty NotifyNewsActivityWorker.jobs
  end

  test "a notification that can't be queued never loses the comment" do
    sign_in_through_steam

    stub_module_method(NotifyNewsActivityWorker, :perform_async, ->(*) { raise "redis down" }) do
      post news_comments_path(@post), params: { news_comment: { body: "still saved" } }
    end

    assert_equal [ "still saved" ], NewsComment.pluck(:body)
  end

  # --- how it looks ---

  test "the like control is a glyph and a bare number: no emoji, no word, no pill" do
    @post.likes.create!(steam_id: "1")
    @post.likes.create!(steam_id: "2")
    sign_in_through_steam

    page

    button = css_select("#feedback button[aria-pressed]").first
    assert_not_nil button
    assert_equal "2", button.text.strip
    assert_not_includes button.to_s, "👍"
    assert_no_match(/rounded-full|border/, button["class"])
    assert_select "#feedback button svg path", 2
  end

  test "once you've liked it the glyph is filled in" do
    sign_in_through_steam
    post news_like_path(@post)

    page

    assert_select "#feedback button[aria-pressed=true] svg[fill=currentColor]"
  end

  test "no 'N comments' heading while there are none, and one once there are" do
    page
    assert_select "#feedback h3", 0
    assert_no_match(/0 comments/, response.body)

    @post.comments.create!(steam_id: "2", display_name: "Reader", body: "Nice one")
    page
    assert_select "#feedback h3", text: "1 comment"
  end
end
