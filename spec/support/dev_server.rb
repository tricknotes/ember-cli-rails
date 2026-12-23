module DevServerHelpers
  # The Vite development server is only available for applications generated
  # with the Vite-based blueprint (`ember-cli >= 6.8`). The dummy application
  # is generated from `EMBER_VERSION`, which also covers older releases.
  def skip_without_vite_blueprint
    unless EmberCli["my-app-dev-server"].paths.vite?
      skip "The development server requires the Vite-based blueprint"
    end
  end

  def dev_server_origin
    EmberCli["my-app-dev-server"].dev_server.origin
  end

  def dev_server_output
    log = EmberCli["my-app-dev-server"].paths.log

    if log.exist?
      log.read
    else
      ""
    end
  end
end

RSpec.configure do |config|
  config.include DevServerHelpers

  # The development server writes its output to a log file, which is out of
  # reach once a CI job has finished: print it with the failure it explains.
  config.after(:each, :dev_server) do |example|
    next unless example.exception

    warn "Development server output for #{example.description.inspect}:"
    warn dev_server_output.last(4_000)

    if respond_to?(:response) && response&.server_error?
      warn "Response body:"
      warn response.body.to_s.first(4_000)
    end
  end
end
