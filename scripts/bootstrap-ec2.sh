#!/usr/bin/env bash
# One-time EC2 setup. Ubuntu 22.04/24.04. Run as ubuntu user: bash bootstrap-ec2.sh
set -euo pipefail

sudo apt-get update
sudo apt-get install -y docker.io nginx curl fontconfig openjdk-17-jre git

# Jenkins (official apt repo)
sudo wget -O /usr/share/keyrings/jenkins-keyring.asc https://pkg.jenkins.io/debian-stable/jenkins.io-2023.key
echo "deb [signed-by=/usr/share/keyrings/jenkins-keyring.asc] https://pkg.jenkins.io/debian-stable binary/" \
  | sudo tee /etc/apt/sources.list.d/jenkins.list >/dev/null
sudo apt-get update && sudo apt-get install -y jenkins

sudo usermod -aG docker jenkins
sudo systemctl enable --now docker jenkins

# state + nginx upstream
sudo mkdir -p /var/lib/kanban /etc/nginx/kanban
sudo chown -R jenkins:jenkins /var/lib/kanban /etc/nginx/kanban
echo 'upstream kanban_app { server 127.0.0.1:3001; }' | sudo tee /etc/nginx/kanban/active.conf >/dev/null
sudo chown jenkins:jenkins /etc/nginx/kanban/active.conf

sudo tee /etc/nginx/conf.d/kanban.conf >/dev/null <<'NGX'
include /etc/nginx/kanban/active.conf;
server {
    listen 80 default_server;
    server_name _;
    location / {
        proxy_pass http://kanban_app;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_connect_timeout 3s;
    }
}
NGX
sudo rm -f /etc/nginx/sites-enabled/default
sudo nginx -t && sudo systemctl enable --now nginx && sudo systemctl reload nginx

# Jenkins may reload nginx and nothing else as root
echo 'jenkins ALL=(root) NOPASSWD: /usr/sbin/nginx -t, /usr/bin/systemctl reload nginx' \
  | sudo tee /etc/sudoers.d/jenkins-kanban >/dev/null
sudo chmod 440 /etc/sudoers.d/jenkins-kanban
sudo visudo -cf /etc/sudoers.d/jenkins-kanban

sudo systemctl restart jenkins
echo "Jenkins unlock password:"; sudo cat /var/lib/jenkins/secrets/initialAdminPassword
