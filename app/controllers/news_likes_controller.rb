# The thumbs-up on a news post: signed-in players only, one each; pressing it again
# takes it back.
class NewsLikesController < ApplicationController
  before_action :require_verified_steam!

  def create
    post = NewsPost.published.find(params[:news_id])
    like = post.likes.find_by(steam_id: verified_steam["id"])
    if like
      like.destroy
    else
      post.likes.create_or_find_by!(steam_id: verified_steam["id"])
      NotifyNewsActivityWorker.enqueue("like")
    end
    redirect_to news_path(post, anchor: "feedback"), status: :see_other
  end
end
