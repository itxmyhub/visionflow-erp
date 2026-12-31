-- Renders every list, report and master page with the common print template.
-- Read-only; run with erp_run_script_bg, results go to ERP_SCRIPT_LOG.
declare
  l_user erp_user_roles.user_name%type;
  l_html clob;
  l_ok   pls_integer := 0;
  l_bad  pls_integer := 0;
  l_rows pls_integer := 0;

  procedure say (p in varchar2) is
    pragma autonomous_transaction;
  begin
    insert into erp_script_log (line) values (substr(p, 1, 3900));
    commit;
  end say;
begin
  select min(user_name) into l_user from erp_user_roles where company_id = 4 and role_code = 'ERP_ADMIN' and is_active = 'Y';
  apex_session.create_session(p_app_id => 110951, p_page_id => 129, p_username => upper(l_user));
  erp_app.load_context;
  for p in (
    select distinct r.page_id
      from apex_application_page_regions r
     where r.application_id = 110951 and r.source_type in ('Interactive Report', 'Interactive Grid')
       and r.page_id not in (11, 13, 15, 17, 19, 21, 23, 25, 27, 29, 121, 123, 125, 129, 131, 133, 141, 143, 145, 147, 161, 163, 165, 167)
     order by 1) loop
    begin
      l_html := erp_print.render('RPT', p.page_id);
      if instr(l_html, 'xp-foot') > 0 and instr(l_html, '<table') > 0 then
        l_ok := l_ok + 1;
        l_rows := l_rows + regexp_count(l_html, '<tr>');
        if p.page_id in (60, 64) then
          say('SAMPLE p' || p.page_id || ' ' || substr(regexp_replace(substr(l_html, instr(l_html, '<thead>'), 900), '<[^>]+>', '|'), 1, 600));
        end if;
      else
        l_bad := l_bad + 1;
        say('FAILED p' || p.page_id || ' ' || substr(regexp_replace(substr(l_html, -600), '<[^>]+>', ' '), 1, 300));
      end if;
    exception
      when others then
        l_bad := l_bad + 1;
        say('FAILED p' || p.page_id || ' ' || substr(sqlerrm || ' ' || dbms_utility.format_error_backtrace, 1, 500));
    end;
  end loop;
  say('statements reports ok ' || l_ok || ' failed ' || l_bad || ' table rows ' || l_rows);
  apex_session.delete_session;
end;
/
