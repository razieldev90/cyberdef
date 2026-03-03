#!/usr/bin/env bash
set -euo pipefail

: "${SSH_USER:=ubuntu}"
: "${SSH_PORT:=22}"

: "${INDEXER_IP:?Set INDEXER_IP}"
: "${SERVER_IP:?Set SERVER_IP}"
: "${DASHBOARD_IP:?Set DASHBOARD_IP}"

: "${INDEXER_NAME:=node-1}"
: "${SERVER_NAME:=wazuh-1}"
: "${DASHBOARD_NAME:=dashboard}"

WAZUH_VER="${WAZUH_VER:-4.14}"

SSH_OPTS="-p ${SSH_PORT} -o StrictHostKeyChecking=accept-new"

remote() { # remote <ip> <cmd...>
  local ip="$1"; shift
  ssh ${SSH_OPTS} "${SSH_USER}@${ip}" "$@"
}

copy_to() { # copy_to <src> <ip> <dst>
  local src="$1" ip="$2" dst="$3"
  scp ${SSH_OPTS} "${src}" "${SSH_USER}@${ip}:${dst}"
}

echo "[*] Genero config.yml..."
cat > /work/config.yml <<YML
nodes:
  indexer:
    - name: ${INDEXER_NAME}
      ip: "${INDEXER_IP}"

  server:
    - name: ${SERVER_NAME}
      ip: "${SERVER_IP}"

  dashboard:
    - name: ${DASHBOARD_NAME}
      ip: "${DASHBOARD_IP}"
YML

echo "[*] Copio config.yml su INDEXER..."
copy_to /work/config.yml "${INDEXER_IP}" "/home/${SSH_USER}/config.yml"

echo "[*] Scarico wazuh-install.sh su INDEXER e genero wazuh-install-files.tar..."
remote "${INDEXER_IP}" "set -e;
  cd /home/${SSH_USER};
  curl -sO https://packages.wazuh.com/${WAZUH_VER}/wazuh-install.sh;
  chmod +x wazuh-install.sh;
  sudo bash ./wazuh-install.sh --generate-config-files
"

echo "[*] Scarico wazuh-install-files.tar dall'INDEXER in locale..."
scp ${SSH_OPTS} "${SSH_USER}@${INDEXER_IP}:/home/${SSH_USER}/wazuh-install-files.tar" "/work/wazuh-install-files.tar"

echo "[*] Copio wazuh-install-files.tar su SERVER e DASHBOARD..."
copy_to /work/wazuh-install-files.tar "${SERVER_IP}" "/home/${SSH_USER}/wazuh-install-files.tar"
copy_to /work/wazuh-install-files.tar "${DASHBOARD_IP}" "/home/${SSH_USER}/wazuh-install-files.tar"

echo "[*] Install INDEXER su ${INDEXER_IP}..."
remote "${INDEXER_IP}" "set -e;
  cd /home/${SSH_USER};
  sudo bash ./wazuh-install.sh --wazuh-indexer ${INDEXER_NAME}
"

echo "[*] Start INDEXER cluster (una sola volta)..."
remote "${INDEXER_IP}" "set -e;
  cd /home/${SSH_USER};
  sudo bash ./wazuh-install.sh --start-cluster
"

echo "[*] Install SERVER (manager+filebeat) su ${SERVER_IP}..."
remote "${SERVER_IP}" "set -e;
  cd /home/${SSH_USER};
  curl -sO https://packages.wazuh.com/${WAZUH_VER}/wazuh-install.sh;
  chmod +x wazuh-install.sh;
  sudo bash ./wazuh-install.sh --wazuh-server ${SERVER_NAME}
"

echo "[*] Install DASHBOARD su ${DASHBOARD_IP}..."
remote "${DASHBOARD_IP}" "set -e;
  cd /home/${SSH_USER};
  curl -sO https://packages.wazuh.com/${WAZUH_VER}/wazuh-install.sh;
  chmod +x wazuh-install.sh;
  sudo bash ./wazuh-install.sh --wazuh-dashboard ${DASHBOARD_NAME}
"

echo
echo "[*] Password admin (da wazuh-install-files.tar generato):"
tar -axf /work/wazuh-install-files.tar wazuh-install-files/wazuh-passwords.txt -O | sed -n '1,160p'
echo
echo "[+] Dashboard: https://${DASHBOARD_IP} (user: admin)"