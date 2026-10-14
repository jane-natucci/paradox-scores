class NewsController < ApplicationController
  def index
    @news_posts = NewsPost.published
    mark_news_read
  end

  def show
    @news_post = NewsPost.published.find(params[:id])
    mark_news_read if @news_post == NewsPost.latest
  end
end
