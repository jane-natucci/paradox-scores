class NewsController < ApplicationController
  def index
    @news_posts = NewsPost.published
    mark_news_read
  end

  def show
    @news_post = NewsPost.published.find(params[:id])
    @comments = @news_post.comments.oldest_first
    @like_count = @news_post.likes.count
    @liked = verified_steam? && @news_post.likes.exists?(steam_id: verified_steam["id"])
    mark_news_read if @news_post == NewsPost.latest
  end
end
