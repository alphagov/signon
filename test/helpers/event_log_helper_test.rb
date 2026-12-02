require "test_helper"

class EventLogHelperTest < ActionView::TestCase
  context "#formatted_message" do
    setup do
      @application = create(:application, name: "<i>app</i>")
      @initiator = create(:user, name: "<b>initiator</b>")
      @log = create(
        :event_log,
        event_id: EventLog::ACCESS_TOKEN_GENERATED.id,
        application: @application,
        initiator: @initiator,
        trailing_message: '<a href="https://example.com">link</a>',
      )
    end

    should "escape the application name inside a strong tag" do
      assert_includes formatted_message(@log), "for <strong>&lt;i&gt;app&lt;/i&gt;</strong>"
    end

    should "escape the initiator name inside a link" do
      assert_includes formatted_message(@log), "&lt;b&gt;initiator&lt;/b&gt;</a>"
    end

    should "escape the trailing message" do
      assert_includes formatted_message(@log), "&lt;a href=&quot;https://example.com&quot;&gt;link&lt;/a&gt;"
    end
  end
end
