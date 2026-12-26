/*
 * Forced include for the luasec sources (see Makefile).
 *
 * luasec ships its own copy of LuaSocket's buffer/io/timeout/usocket code. Those
 * functions have the same names as in the LuaSocket 2.0.2 that is linked into the
 * same executable, so they are renamed here to keep both copies apart.
 * Generated from `nm` of the luasec objects; no luasec source file is modified.
 */
#ifndef FLEXHUB_LSEC_RENAME_H
#define FLEXHUB_LSEC_RENAME_H
#define buffer_init                  lsec_ls_buffer_init
#define buffer_isempty               lsec_ls_buffer_isempty
#define buffer_meth_getstats         lsec_ls_buffer_meth_getstats
#define buffer_meth_receive          lsec_ls_buffer_meth_receive
#define buffer_meth_send             lsec_ls_buffer_meth_send
#define buffer_meth_setstats         lsec_ls_buffer_meth_setstats
#define buffer_open                  lsec_ls_buffer_open
#define io_init                      lsec_ls_io_init
#define io_strerror                  lsec_ls_io_strerror
#define socket_accept                lsec_ls_socket_accept
#define socket_bind                  lsec_ls_socket_bind
#define socket_close                 lsec_ls_socket_close
#define socket_connect               lsec_ls_socket_connect
#define socket_create                lsec_ls_socket_create
#define socket_destroy               lsec_ls_socket_destroy
#define socket_gaistrerror           lsec_ls_socket_gaistrerror
#define socket_gethostbyaddr         lsec_ls_socket_gethostbyaddr
#define socket_gethostbyname         lsec_ls_socket_gethostbyname
#define socket_hoststrerror          lsec_ls_socket_hoststrerror
#define socket_ioerror               lsec_ls_socket_ioerror
#define socket_listen                lsec_ls_socket_listen
#define socket_open                  lsec_ls_socket_open
#define socket_read                  lsec_ls_socket_read
#define socket_recv                  lsec_ls_socket_recv
#define socket_recvfrom              lsec_ls_socket_recvfrom
#define socket_select                lsec_ls_socket_select
#define socket_send                  lsec_ls_socket_send
#define socket_sendto                lsec_ls_socket_sendto
#define socket_setblocking           lsec_ls_socket_setblocking
#define socket_setnonblocking        lsec_ls_socket_setnonblocking
#define socket_shutdown              lsec_ls_socket_shutdown
#define socket_strerror              lsec_ls_socket_strerror
#define socket_waitfd                lsec_ls_socket_waitfd
#define socket_write                 lsec_ls_socket_write
#define timeout_get                  lsec_ls_timeout_get
#define timeout_getretry             lsec_ls_timeout_getretry
#define timeout_getstart             lsec_ls_timeout_getstart
#define timeout_gettime              lsec_ls_timeout_gettime
#define timeout_init                 lsec_ls_timeout_init
#define timeout_markstart            lsec_ls_timeout_markstart
#define timeout_meth_settimeout      lsec_ls_timeout_meth_settimeout
#define timeout_open                 lsec_ls_timeout_open
#endif
