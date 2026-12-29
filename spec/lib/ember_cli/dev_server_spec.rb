require "webrick"

require "ember_cli/dev_server"

describe EmberCli::DevServer do
  describe "#origin" do
    it "defaults to the loopback interface" do
      dev_server = build_dev_server(options: { port: 4200 })

      origin = dev_server.origin

      expect(origin).to eq("http://127.0.0.1:4200")
    end

    it "honors a configured host and port" do
      dev_server = build_dev_server(options: { host: "0.0.0.0", port: 1234 })

      origin = dev_server.origin

      expect(origin).to eq("http://0.0.0.0:1234")
    end

    it "accepts string keys" do
      dev_server = build_dev_server(options: { "host" => "0.0.0.0", "port" => 1234 })

      origin = dev_server.origin

      expect(origin).to eq("http://0.0.0.0:1234")
    end

    it "honors a configured origin" do
      dev_server = build_dev_server(
        options: { host: "0.0.0.0", port: 4200, origin: "http://localhost:4200" },
      )

      origin = dev_server.origin

      expect(origin).to eq("http://localhost:4200")
    end

    it "strips a trailing slash from a configured origin" do
      dev_server = build_dev_server(options: { origin: "http://localhost:4200/" })

      origin = dev_server.origin

      expect(origin).to eq("http://localhost:4200")
    end
  end

  describe "#port" do
    it "allocates an available port when none is configured" do
      dev_server = build_dev_server

      port = dev_server.port

      expect(port).to be > 0
      expect(dev_server.port).to eq(port)
    end
  end

  describe "#start" do
    it "boots the development server and waits for it to answer" do
      server = null_server
      shell = FakeShell.new { |host, port| server.listen(host, port) }
      dev_server = build_dev_server(shell: shell)

      started = dev_server.start

      expect(started).to be true
      expect(shell.started_with).to eq(host: "127.0.0.1", port: dev_server.port)
    end

    it "waits out the port probe a booting development server listens with" do
      server = null_server
      shell = FakeShell.new do |host, port|
        probe_port_before_listening(server, host, port)
      end
      dev_server = build_dev_server(shell: shell)

      started = dev_server.start

      expect(started).to be true
      expect(server).to be_listening
    end

    it "waits for a server that accepts connections before it answers" do
      stub_const("EmberCli::DevServer::PING_TIMEOUT", 0.1)
      server = null_server
      server.listen("127.0.0.1", 0, answer_after: 0.5)
      shell = FakeShell.new(running: false)
      dev_server = build_dev_server(shell: shell, options: { port: server.port })

      started = dev_server.start

      expect(started).to be true
      expect(server).to be_listening
      expect(shell.started_with).to be_nil
    end

    it "reuses a development server that is already listening" do
      server = null_server
      server.listen("127.0.0.1", 0)
      shell = FakeShell.new
      dev_server = build_dev_server(shell: shell, options: { port: server.port })

      started = dev_server.start

      expect(started).to be true
      expect(shell.started_with).to be_nil
    end

    it "connects through the loopback interface when bound to every interface" do
      server = null_server
      server.listen("127.0.0.1", 0)
      shell = FakeShell.new
      dev_server = build_dev_server(
        shell: shell,
        options: { host: "0.0.0.0", port: server.port },
      )

      started = dev_server.start

      expect(started).to be true
      expect(shell.started_with).to be_nil
    end

    it "raises when the development server exits before it answers" do
      shell = FakeShell.new(running: false)
      dev_server = build_dev_server(shell: shell)

      expect { dev_server.start }.to raise_error(
        EmberCli::BuildError,
        /failed to start its development server/,
      )
    end

    it "raises when the development server does not answer in time" do
      dev_server = build_dev_server(options: { timeout: 0 })

      expect { dev_server.start }.to raise_error(
        EmberCli::BuildError,
        /timed out after 0 seconds/,
      )
    end
  end

  describe "#index_html" do
    it "returns the document served by the development server" do
      server = null_server
      server.listen("127.0.0.1", 0, body: "<html></html>")
      dev_server = build_dev_server(options: { port: server.port })

      index_html = dev_server.index_html

      expect(index_html).to eq("<html></html>")
      expect(server.requested_paths).to eq(["/"])
    end

    it "raises when the development server fails to render the document" do
      server = null_server
      server.listen("127.0.0.1", 0, status: 500, body: "Internal Server Error")
      dev_server = build_dev_server(options: { port: server.port })

      expect { dev_server.index_html }.to raise_error(
        EmberCli::BuildError,
        /responded with 500/,
      )
    end
  end

  describe "#get" do
    it "requests a path from the development server" do
      server = null_server
      server.listen("127.0.0.1", 0, body: "png-bytes")
      dev_server = build_dev_server(options: { port: server.port })

      response = dev_server.get("/assets/logo.png?v=1")

      expect(response.body).to eq("png-bytes")
      expect(server.requested_paths).to eq(["/assets/logo.png?v=1"])
    end

    it "requests the development server itself, not the configured origin" do
      server = null_server
      server.listen("127.0.0.1", 0, body: "ok")
      dev_server = build_dev_server(
        options: {
          host: "0.0.0.0",
          port: server.port,
          origin: "http://origin.invalid:9999",
        },
      )

      response = dev_server.get("/")

      expect(response.body).to eq("ok")
    end

    it "ignores a configured HTTP proxy" do
      server = null_server
      server.listen("127.0.0.1", 0, body: "ok")
      dev_server = build_dev_server(options: { port: server.port })

      response = with_env("http_proxy" => "http://proxy.invalid:3128") do
        dev_server.get("/")
      end

      expect(response.body).to eq("ok")
    end

    it "raises when the development server is unreachable" do
      dev_server = build_dev_server(options: { port: unused_port })
      allow(dev_server).to receive(:start).and_return(true)

      expect { dev_server.get("/") }.to raise_error(
        EmberCli::BuildError,
        /could not reach its development server/,
      )
    end
  end

  # A stand-in for `EmberCli::Shell` that records how the development server
  # was booted, and optionally boots a stub HTTP server in its place.
  class FakeShell
    attr_reader :started_with

    def initialize(running: true, &on_start)
      @running = running
      @on_start = on_start
    end

    def start_dev_server(host:, port:)
      @started_with = { host: host, port: port }
      @on_start&.call(host, port)
    end

    def dev_server_running?
      @running
    end
  end

  # A stub for Vite's development server.
  class NullServer
    attr_reader :port, :requested_paths

    def initialize
      @requested_paths = []
    end

    # WEBrick listens on its port from the moment it is created, and answers
    # the connections it accepted once it is started: with `answer_after`,
    # the port accepts connections that nothing answers for that long.
    def listen(host, port, status: 200, body: "", answer_after: 0)
      @server = WEBrick::HTTPServer.new(
        BindAddress: host,
        Port: port,
        Logger: WEBrick::Log.new(File::NULL),
        AccessLog: [],
      )
      @port = @server.config[:Port]

      @server.mount_proc "/" do |request, response|
        if request["accept"] == "text/x-vite-ping"
          response.status = 204
        else
          @requested_paths << [request.path, request.query_string].compact.
            reject(&:empty?).join("?")
          response.status = status
          response.body = body
        end
      end

      @thread = Thread.new do
        sleep answer_after
        @server.start
      end
      wait_until_running if answer_after.zero?

      @port
    end

    def listening?
      @server&.status == :Running
    end

    def shutdown
      if @server
        wait_until_running
        @server.shutdown
      end

      @thread&.join
    end

    private

    # Not `shutdown` straight after `Thread.new`: `GenericServer#shutdown` is
    # a no-op until `#start` has set up its shutdown pipe, and a new thread
    # is not guaranteed to have run by the time the example finishes (on
    # Ruby 4.0 it usually has not). Shutting down such a server leaves it
    # looping forever, and the join in `#shutdown` never returns.
    def wait_until_running
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5

      until @server.status == :Running
        if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
          raise "The stub development server did not start within 5 seconds"
        end

        sleep 0.01
      end
    end
  end

  def null_server
    NullServer.new.tap { |server| servers << server }
  end

  def servers
    @servers ||= []
  end

  after do
    probes.each(&:join)
    servers.each(&:shutdown)
  end

  # Vite finds out whether its port is taken by listening on it and closing
  # again before it binds its HTTP server, so the port accepts connections
  # that nothing answers for a moment.
  def probe_port_before_listening(server, host, port)
    probe = TCPServer.new(host, port)

    probes << Thread.new do
      sleep 0.3
      probe.close
      server.listen(host, port)
    end
  end

  def probes
    @probes ||= []
  end

  def unused_port
    server = TCPServer.new("127.0.0.1", 0)

    begin
      server.addr[1]
    ensure
      server.close
    end
  end

  def with_env(variables)
    original = variables.keys.index_with { |key| ENV[key] }
    ENV.update(variables)

    yield
  ensure
    original.each { |key, value| ENV[key] = value }
  end

  def build_dev_server(shell: FakeShell.new, options: {})
    EmberCli::DevServer.new(
      name: "my-app",
      paths: double("EmberCli::PathSet", log: "log/ember-my-app.development.log"),
      shell: shell,
      options: options,
    )
  end
end
