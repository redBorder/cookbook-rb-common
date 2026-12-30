# Cookbook:: rb-common
# Provider:: config

action :configure do
  # nofile settings
  hard = new_resource.hard
  soft = new_resource.soft
  sensor_role = new_resource.sensor_role

  template '/etc/security/limits.d/10-nofile.conf' do
    source '10-nofile.conf.erb'
    cookbook 'rb-common'
    owner 'root'
    owner 'root'
    mode '644'
    retries 2
    variables(soft: soft,
              hard: hard)
  end

  if sensor_role
    sensor_id = node['redborder']['sensor_id']
    sensor_id = sensor_id.nil? ? 0 : sensor_id.to_i

    template '/etc/rb-id' do
      source 'variable.erb'
      cookbook 'rb-common'
      owner 'root'
      group 'root'
      mode '600'
      retries 2
      backup false
      variables(variable: sensor_id)
    end

    template '/etc/chef/role.json' do
      source 'role.json.erb'
      cookbook 'rb-common'
      owner 'root'
      group 'root'
      mode '644'
      retries 2
      variables(sensor_role: sensor_role, sensor_id: sensor_id)
    end

    template '/etc/chef/role-once.json' do
      source 'role-once.json.erb'
      cookbook 'rb-common'
      owner 'root'
      group 'root'
      mode '644'
      retries 2
      variables(sensor_role: sensor_role, sensor_id: sensor_id)
    end
  end

  # CA of the manager, only for the sensors
  manager_ca = RbCommon::ManagerCa.fetch if node['redborder']['sensor_id'].to_i > 0

  if manager_ca
    # These services only read the CA when they start
    ca_services = %w(redborder-monitor k2http redborder-satellite)

    ca_services.each do |ca_service|
      execute "restart_#{ca_service}_manager_ca" do
        command "systemctl restart #{ca_service}"
        only_if "systemctl is-active --quiet #{ca_service}"
        action :nothing
      end
    end

    file RbCommon::ManagerCa::PATH do
      content manager_ca
      owner 'root'
      group 'root'
      mode '644'
      ca_services.each { |ca_service| notifies :run, "execute[restart_#{ca_service}_manager_ca]", :delayed }
    end

    execute 'update_ca_trust' do
      command 'update-ca-trust extract'
      action :nothing
    end

    file RbCommon::ManagerCa::TRUST_ANCHOR do
      content manager_ca
      owner 'root'
      group 'root'
      mode '644'
      notifies :run, 'execute[update_ca_trust]', :immediately
    end

    directory RbCommon::ManagerCa::VERIFIED_DIR do
      owner 'root'
      group 'root'
      mode '755'
    end

    # The clients of each service read these files to enable the verification
    RbCommon::ManagerCa.hosts(node['redborder']['cdomain']).each do |manager_host|
      file "#{RbCommon::ManagerCa::VERIFIED_DIR}/#{manager_host}" do
        content "The certificate of #{manager_host} has to be verified\n"
        owner 'root'
        group 'root'
        mode '644'
        # k2http and redborder-monitor only trust the CA of the manager, and they use http2k
        only_if do
          !::File.exist?("#{RbCommon::ManagerCa::VERIFIED_DIR}/#{manager_host}") &&
            RbCommon::ManagerCa.valid_certificate?(manager_host, manager_ca, system_cas: !manager_host.start_with?('http2k.'))
        end
      end
    end

    RbCommon::ManagerCa::CHEF_TRUSTED_CERTS.each do |trusted_certs|
      directory trusted_certs do
        recursive true
        owner 'root'
        group 'root'
        mode '755'
      end

      file "#{trusted_certs}/redborder-ca.crt" do
        content manager_ca
        owner 'root'
        group 'root'
        mode '644'
      end
    end

    # chef-client reads its configuration again after this run
    execute 'reload_chef_client_manager_ca' do
      command 'systemctl kill --kill-who=main -s HUP chef-client'
      only_if 'systemctl is-active --quiet chef-client'
      action :nothing
    end

    RbCommon::ManagerCa::CHEF_CONFIGS.each do |chef_config|
      ruby_block "verify_manager_certificate_in_#{chef_config}" do
        block { RbCommon::ManagerCa.chef_verify!(chef_config) }
        only_if do
          ::File.exist?(chef_config) && !RbCommon::ManagerCa.chef_verifies?(chef_config) &&
            RbCommon::ManagerCa.valid_certificate?(URI(Chef::Config[:chef_server_url]).host, manager_ca)
        end
        notifies :run, 'execute[reload_chef_client_manager_ca]', :delayed
      end
    end
  end

  # CLI Banner configuration
  template '/etc/cli_banner' do
    source 'cli_banner.erb'
    cookbook 'rb-common'
    owner 'root'
    owner 'root'
    mode '644'
    retries 2
  end

  service 'sshd' do
    action :nothing
  end

  # ssh configuration
  template '/etc/ssh/sshd_config' do
    source 'sshd_config.erb'
    cookbook 'rb-common'
    owner 'root'
    group 'root'
    mode '755'
    retries 2
    notifies :restart, 'service[sshd]', :delayed
  end
end
