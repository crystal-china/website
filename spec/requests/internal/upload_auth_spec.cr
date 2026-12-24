require "../../spec_helper"

private def upload_auth_session(user : User? = nil) : Tuple(ApiClient, String)
  path = user ? "/?backdoor_user_id=#{user.id}" : "/"
  response = ApiClient.new.get(path)
  response.status_code.should eq(200)
  token = XML.parse_html(response.body).xpath_node("//meta[@name='csrf-token']").not_nil!["content"]
  headers = HTTP::Headers.new
  HTTP::Cookies.from_server_headers(response.headers).add_request_headers(headers)

  {ApiClient.new.headers(Cookie: headers["Cookie"], "Content-Type": ""), token}
end

describe Internal::Uploads::Authorize do
  around_each do |example|
    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: true) do
      example.run
    end
  end

  it "authorizes an empty request with a valid login and CSRF header" do
    client, token = upload_auth_session(UserFactory.create)

    response = client.headers("X-CSRF-TOKEN": token).exec_raw(Internal::Uploads::Authorize, "")

    response.status_code.should eq(204)
    response.body.should eq("")
    response.headers["Location"]?.should be_nil
  end

  it "rejects missing and incorrect CSRF headers without redirecting" do
    {nil, "incorrect-token"}.each do |token|
      client, _ = upload_auth_session(UserFactory.create)
      client.headers("X-CSRF-TOKEN": token) if token

      response = client.exec_raw(Internal::Uploads::Authorize, "")

      response.status_code.should eq(403)
      response.body.should eq("")
      response.headers["Location"]?.should be_nil
    end
  end

  it "rejects guests even with a valid CSRF token" do
    client, token = upload_auth_session

    response = client.headers("X-CSRF-TOKEN": token).exec_raw(Internal::Uploads::Authorize, "")

    response.status_code.should eq(401)
    response.body.should eq("")
    response.headers["Location"]?.should be_nil
  end

  it "rejects an invalidated login even with its valid CSRF token" do
    user = UserFactory.create
    client, token = upload_auth_session(user)
    UpdateUser.update!(user, password: "new-password", password_confirmation: "new-password")

    response = client.headers("X-CSRF-TOKEN": token).exec_raw(Internal::Uploads::Authorize, "")

    response.status_code.should eq(401)
    response.headers["Location"]?.should be_nil
  end
end
