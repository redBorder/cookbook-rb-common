module RbCommon
  # CA that signs the certificates of the manager (cookbook nginx creates it)
  module ManagerCa
    require 'openssl'

    PATH = '/etc/redborder/manager-ca.crt'.freeze
    # The programs without an option for the CA, as snort3, use the CAs of the system
    TRUST_ANCHOR = '/etc/pki/ca-trust/source/anchors/redborder-manager-ca.crt'.freeze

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
