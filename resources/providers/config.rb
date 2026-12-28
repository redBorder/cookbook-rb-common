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
    ca_services = %w(redborder-monitor k2http)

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
