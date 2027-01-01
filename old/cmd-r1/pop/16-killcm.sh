. files/cm.sh; . files/killcm.sh; cp files/rd.py files/ctl.py py/; vm 'dpkg -l | grep -i rustdesk | cut -c1-90'; killcm master
old151; vmreboot 30; login_q 40; vm 'dpkg -l | grep -i rustdesk | cut -c1-90'; killcm una151
