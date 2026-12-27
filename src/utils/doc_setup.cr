module DocSetup
  def self.guide_url(*, filename : String) : String
    "https://github.com/crystal-china/website/blob/master/docs/#{URI.encode_path(filename)}"
  end

  def self.missing_files : Array(String)
    [DocNavigation::CONFIG_PATH, "public/markdowns/index.md"].reject { |path| File.file?(path) }
  end
end
