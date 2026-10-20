# Comments on a news post: signed-in players write them, and delete their own;
# I (see ApplicationController#owner?) can delete any.
class NewsCommentsController < ApplicationController
  before_action :require_verified_steam!

  def create
    post = NewsPost.published.find(params[:news_id])
    comment = post.comments.new(
      steam_id: verified_steam["id"], display_name: verified_steam["name"], avatar_url: verified_steam["avatar"],
      body: params.dig(:news_comment, :body)
    )
    if comment.save
      NotifyNewsActivityWorker.enqueue("comment")
      redirect_to news_path(post, anchor: "feedback"), notice: "Thanks, your comment is up.", status: :see_other
    else
      flash[:comment_draft] = params.dig(:news_comment, :body).to_s.first(NewsComment::MAX_LENGTH + 50)
      redirect_to news_path(post, anchor: "comment-form"), alert: comment.errors.full_messages.to_sentence, status: :see_other
    end
  end

  def destroy
    post = NewsPost.find(params[:news_id])
    comment = post.comments.find(params[:id])
    if owner? || comment.steam_id == verified_steam["id"]
      comment.destroy
      redirect_to news_path(post, anchor: "feedback"), notice: "Comment deleted.", status: :see_other
    else
      redirect_to news_path(post), alert: "You can only delete your own comments.", status: :see_other
    end
  end
end
