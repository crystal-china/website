class Notifications::Read < BrowserAction
  post "/notifications/:id/read" do
    notification = NotificationQuery.new.user_id(current_user.id).id(id).first?

    return head 404 if notification.nil?

    SaveNotification.update!(notification, read_at: Time.utc) if notification.read_at.nil?

    redirect to: notification.url
  end
end
