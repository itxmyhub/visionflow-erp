-- =============================================================================
-- Purchase ERP - 16: background script runner
-- Runs an uploaded script (see erp_run_script) as a scheduler job, so long
-- page builds are not cut off by the web request timeout. Output goes to
-- ERP_SCRIPT_LOG.
-- =============================================================================

declare
  l_n number;
begin
  select count(*) into l_n from user_tables where table_name = 'ERP_SCRIPT_LOG';
  if l_n = 0 then
    execute immediate 'create table erp_script_log (
      log_id    number generated always as identity primary key,
      file_name varchar2(200),
      logged_at timestamp default systimestamp,
      line      varchar2(4000))';
  end if;
end;
/

create or replace procedure erp_run_script_logged (p_file_name in varchar2) is
  l_lines dbms_output.chararr;
  l_count integer := 1000;
  procedure flush is
  begin
    loop
      l_count := 1000;
      dbms_output.get_lines(l_lines, l_count);
      exit when l_count = 0;
      for i in 1 .. l_count loop
        insert into erp_script_log (file_name, line) values (p_file_name, substr(l_lines(i), 1, 4000));
      end loop;
      commit;
    end loop;
  end;
begin
  dbms_output.enable(null);
  insert into erp_script_log (file_name, line) values (p_file_name, 'START');
  commit;
  begin
    erp_run_script(p_file_name);
  exception
    when others then
      dbms_output.put_line('RUNNER ERROR: ' || sqlerrm || ' ' || dbms_utility.format_error_backtrace);
  end;
  flush;
  insert into erp_script_log (file_name, line) values (p_file_name, 'END');
  commit;
end erp_run_script_logged;
/

create or replace procedure erp_run_script_bg (p_file_name in varchar2) is
begin
  dbms_scheduler.create_job(
    job_name   => dbms_scheduler.generate_job_name('ERP_SCRIPT_'),
    job_type   => 'PLSQL_BLOCK',
    job_action => 'begin erp_run_script_logged(''' || replace(p_file_name, '''', '''''') || '''); end;',
    enabled    => true,
    auto_drop  => true);
end erp_run_script_bg;
/
