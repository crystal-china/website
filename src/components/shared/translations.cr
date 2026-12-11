class Shared::Translations < BaseComponent
  def render : Nil
    script type: "application/json", id: "i18n-messages" do
      raw messages.to_json.gsub("<", "\\u003c")
    end
  end

  private def messages : Hash(String, String)
    {
      "invalid_request"    => r("errors.show.invalid_params").t,
      "forbidden"          => r("errors.show.forbidden").t,
      "not_found"          => r("errors.show.not_found").t,
      "server_error"       => r("errors.show.default_error").t,
      "tip"                => r("javascript.tip").t,
      "sign_in_required"   => r("javascript.sign_in_required").t,
      "conflict"           => r("javascript.conflict").t,
      "topic_closed"       => r("javascript.topic_closed").t,
      "offline"            => r("javascript.offline").t,
      "timeout"            => r("javascript.timeout").t,
      "connection_failed"  => r("javascript.connection_failed").t,
      "interaction_failed" => r("javascript.interaction_failed").t,
      "file_too_large"     => r("javascript.file_too_large").t(size: "%{size}"),
      "upload_failed"      => r("javascript.upload_failed").t(message: "%{message}"),
      "upload_error"       => r("javascript.upload_error").t,
      "copy"               => r("javascript.copy").t,
      "copied"             => r("javascript.copied").t,
      "quote"              => r("common.quote").t,
    }
  end
end
