require "test_helper"

class CheckEu5IconUrlsWorkerTest < ActiveSupport::TestCase
  test "delegates to CheckEu5IconUrls" do
    called = false

    stub_module_method(CheckEu5IconUrls, :call, -> { called = true }) do
      CheckEu5IconUrlsWorker.new.perform
    end

    assert called
  end
end
