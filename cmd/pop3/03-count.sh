vm 'echo "core dumps of rustdesk, all: $(coredumpctl list --no-pager | grep -c "rustdesk$\|rustdesk ")"; coredumpctl list --no-pager | grep SIG | awk "{print \$3}" | cut -c1-5 | sort | uniq -c'
