module RbCommon
  # CA that signs the certificates of the manager (cookbook nginx creates it)
  module ManagerCa
    require 'openssl'
    require 'socket'
    require 'timeout'
    require 'uri'

    PATH = '/etc/redborder/manager-ca.crt'.freeze
    # The programs without an option for the CA, as snort3, use the CAs of the system
    TRUST_ANCHOR = '/etc/pki/ca-trust/source/anchors/redborder-manager-ca.crt'.freeze
    SYSTEM_CAS = '/etc/pki/tls/certs/ca-bundle.crt'.freeze
    # Chef and knife only read the first certificate of each file of these directories
    CHEF_TRUSTED_CERTS = %w(/etc/chef/trusted_certs /root/.chef/trusted_certs).freeze
    CHEF_CONFIGS = %w(/etc/chef/client.rb /root/.chef/knife.rb).freeze
    # One file per service of the manager whose certificate was valid once. The clients of
    # that service verify it from then on, and nothing here disables it again.
    VERIFIED_DIR = '/etc/redborder/manager-tls'.freeze
    SCRIPTS = '/usr/lib/redborder/scripts'.freeze
    TIMEOUT = 5

    # Services of the manager used by this sensor
    def self.hosts(cdomain)
      hosts = ["http2k.#{cdomain}"]
      hosts << "webui.#{cdomain}" if ::File.exist?("#{SCRIPTS}/rb_get_sensor_rules.rb")
      hosts << "data.#{cdomain}" if ::File.exist?("#{SCRIPTS}/rb_get_bulkstats_columns.rb")
      hosts.push("rb-reputation.#{cdomain}", "s3.service.#{cdomain}") if ::File.exist?("#{SCRIPTS}/rb_mail_dissection.rb")
      hosts << "redborder-hub.#{cdomain}" if ::File.exist?('/usr/bin/redborder-satellite')
      # The scanner and the net tools connect to the webui with this name
      if ::File.exist?('/usr/lib/redborder/bin/rb-scanner') || ::File.exist?('/opt/redborder-net-tools/redborder_net_tools.rb')
        hosts << "webui.service.#{cdomain}"
      end
      hosts
    end

    # True if the certificate of the host is valid for the CA. With system_cas, also if it is
    # valid for the CAs of the system (the manager can have a certificate of the customer)
    def self.valid_certificate?(host, pem, system_cas: false, port: 443)
      store = OpenSSL::X509::Store.new
      store.add_file(SYSTEM_CAS) if system_cas && ::File.exist?(SYSTEM_CAS)
      begin
        store.add_cert(OpenSSL::X509::Certificate.new(pem))
      rescue OpenSSL::X509::StoreError
        Chef::Log.debug('The CA of the manager is already in the CAs of the system')
      end
      context = OpenSSL::SSL::SSLContext.new
      context.set_params(cert_store: store, verify_mode: OpenSSL::SSL::VERIFY_PEER)
      tcp = Socket.tcp(host, port, connect_timeout: TIMEOUT)
      ssl = OpenSSL::SSL::SSLSocket.new(tcp, context)
      ssl.hostname = host
      Timeout.timeout(TIMEOUT) { ssl.connect }
      ssl.post_connection_check(host)
      true
    rescue StandardError => e
      Chef::Log.warn("The certificate of #{host} is still not verified by this sensor: #{e.message}")
      false
    ensure
      ssl&.close
      tcp&.close
    end

    def self.chef_verifies?(file)
      ::File.read(file).match?(/^\s*ssl_verify_mode\s+:verify_peer/)
    end

    def self.chef_verify!(file)
      lines = ::File.readlines(file).grep_v(/^\s*ssl_verify_mode/)
      lines[-1] = "#{lines[-1].chomp}\n" unless lines.empty?
      ::File.write(file, "#{lines.join}ssl_verify_mode          :verify_peer\n")
    end

    # PEM of the CA, or nil if it is not available. The installed one is kept then
    def self.fetch
      pem = Chef::DataBagItem.load('rBglobal', 'manager_ca')['crt'].to_s # rubocop:disable Chef/Modernize/DatabagHelpers
      return pem if ca?(pem)

      Chef::Log.error('The CA of the manager in the data bag rBglobal is not a valid CA certificate')
      nil
    rescue Net::HTTPClientException => e
      # The managers of older versions do not have a CA
      if e.response&.code == '404'
        Chef::Log.info('The manager has not published its CA')
      else
        Chef::Log.error("Failed to load the CA of the manager: #{e.message}")
      end
      nil
    rescue StandardError => e
      Chef::Log.error("Failed to load the CA of the manager: #{e.message}")
      nil
    end

    def self.ca?(pem)
      OpenSSL::X509::Certificate.new(pem).extensions.any? do |extension|
        extension.oid == 'basicConstraints' && extension.value.include?('CA:TRUE')
      end
    rescue OpenSSL::X509::CertificateError
      false
    end
  end
end
