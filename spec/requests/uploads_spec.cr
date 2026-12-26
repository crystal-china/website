require "../spec_helper"

describe Uploads do
  it "rejects files above 2 MiB before forwarding and accepts the exact size boundary for type detection" do
    Lucky::ProtectFromForgery.temp_config(allow_forgery_protection: false) do
      user = UserFactory.create

      {
        {2 * 1024 * 1024, HTTP::Status::UNSUPPORTED_MEDIA_TYPE},
        {2 * 1024 * 1024 + 1, HTTP::Status::PAYLOAD_TOO_LARGE},
      }.each do |size, expected_status|
        body = IO::Memory.new
        boundary = "upload-limit-spec"
        HTTP::FormData.build(body, boundary) do |form|
          form.field("backdoor_user_id", user.id.to_s)
          form.file("source", IO::Memory.new("x" * size), HTTP::FormData::FileMetadata.new(filename: "image.png"))
        end

        response = ApiClient.new
          .headers("Content-Type": "multipart/form-data; boundary=#{boundary}")
          .exec_raw(Uploads, body.rewind)

        response.status_code.should eq(expected_status.value)
        JSON.parse(response.body)["status"].as_s.should eq("failed")
      end
    end
  end
end
