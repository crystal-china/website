class Internal::Uploads::Authorize < BrowserAction
  include Auth::AllowGuests

  post "/internal/uploads/authorize" do
    current_user? ? head :no_content : head :unauthorized
  end
end
