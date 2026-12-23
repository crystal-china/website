class Internal::UploadAuth < BrowserAction
  include Auth::AllowGuests

  post "/internal/upload_auth" do
    current_user? ? head :no_content : head :unauthorized
  end
end
