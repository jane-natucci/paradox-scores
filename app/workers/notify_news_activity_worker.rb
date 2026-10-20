# Tells my phone (through ntfy) that someone commented on or liked a news post.
# Generic text only -- see Ntfy for why. Does nothing when ntfy isn't set up.
class NotifyNewsActivityWorker
  include Sidekiq::Job

  sidekiq_options queue: :default, retry: 3

  MESSAGES = {
    "comment" => [ "💬 News post", "Someone left a comment" ],
    "like" => [ "👍 News post", "Someone gave it a thumbs-up" ]
  }.freeze

  def perform(kind)
    return unless Ntfy.configured?

    title, message = MESSAGES.fetch(kind)
    Ntfy.publish(title: title, message: message)
  end

  # Called from the controllers: a failed notification must never fail the like
  # or the comment that caused it.
  def self.enqueue(kind)
    perform_async(kind)
  rescue StandardError => error
    Rails.logger.warn("News activity push not queued: #{error.class}: #{error.message}")
  end
end
