class BugReport < ApplicationRecord
  belongs_to :user

  validates :message, presence: true

  after_create_commit -> { BugReportMailer.notify(self).deliver_later }
end
