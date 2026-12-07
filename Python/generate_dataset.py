def write_csv(path, table, rows):
    path.parent.mkdir(parents=True,exist_ok=True)
    with path.open('w',encoding='utf-8',newline='') as f:
        w=csv.writer(f); w.writerow(COLS[table]); w.writerows(rows)

def literal(value):
    if value is None: return 'NULL'
    if isinstance(value,(int,Decimal)): return str(value)
    # Seed script explicitly uses normal backslash escaping; double quotes not needed.
    return "'" + str(value).replace('\\','\\\\').replace("'","''") + "'"

def main():
    courses = [
        (1,'Data Analytics',6,45000,'Hybrid'),(2,'Data Science',8,75000,'Online'),
        (3,'AI & Machine Learning',9,95000,'Hybrid'),(4,'Full Stack Development',6,60000,'Hybrid'),
        (5,'Digital Marketing',4,35000,'Online'),(6,'Banking & Finance',6,55000,'Offline'),
        (7,'Business Analytics',6,50000,'Online'),(8,'Cloud Computing',6,65000,'Hybrid')]
    fees = {r[0]:r[3] for r in courses}
    counsellors = []
    for i in range(1,31):
        counsellors.append((i,fake.name(),f'counsellor{i:02d}@example.com',CITIES[(i-1)%8],between(date(2023,1,1),START)))
    staff_by_city = {c:[r[0] for r in counsellors if r[3]==c] for c in CITIES}
    # 23 months; seasonality peaks around June-August and January.
    days = [START+timedelta(days=i) for i in range((END-START).days+1)]
    seasonal = {1:1.25,2:0.9,3:0.95,4:0.9,5:1.05,6:1.4,7:1.5,8:1.3,9:1.0,10:0.8,11:0.95,12:0.75}
    dates_by_status = {}
    for status in STATUS_COUNTS:
        # Active statuses are more recent, with some stale leads for follow-up analysis.
        if status=='New':
            ds=days[-45:]; weights=[1]*len(ds)
        elif status in ('Contacted','Qualified','Negotiation'):
            ds=days; weights=[seasonal[d.month]*(0.12+3*((d-START).days/(END-START).days)**5) for d in ds]
        else:
            ds=days[:-14]; weights=[seasonal[d.month] for d in ds]
        dates_by_status[status]=rng.choices(ds,weights=weights,k=STATUS_COUNTS[status])
    # Pair date with status, then sort to assign chronological lead IDs.
    timeline=sorted((d,s) for s,ds in dates_by_status.items() for d in ds)
    leads=[]; enrolments=[]
    for i,(lead_date,status) in enumerate(timeline,1):
        city=rng.choices(CITIES,[18,18,17,13,12,9,7,6])[0]
        source_weights=[23,17,10,10,10,10,7,6,2,5]
        if status=='Enrolled': source_weights=[19,11,6,12,12,19,9,5,3,4]
        source=rng.choices(SOURCES,source_weights)[0]
        course=rng.choices(range(1,9),[23,19,15,13,8,7,9,6])[0]
        staff=rng.choice(staff_by_city[city])
        contact=None; follow=None; enrol_date=None
        if status=='Enrolled':
            enrol_date=between(lead_date+timedelta(days=1),min(END,lead_date+timedelta(days=45)))
            contact=between(lead_date,enrol_date)
        elif status=='Lost':
            contact=between(lead_date,min(END,lead_date+timedelta(days=45)))
        elif status=='New':
            follow=lead_date+timedelta(days=rng.randint(0,3))
        else:
            contact=between(lead_date,min(END,lead_date+timedelta(days=60)))
            follow=contact+timedelta(days=rng.randint(1,14))
        email=None if rng.random()<0.035 else f'student{i:05d}@example.com'
        phone=None if rng.random()<0.025 else f'000{i:07d}'
        leads.append((i,fake.name(),email,phone,city,source,course,staff,lead_date,status,contact,follow))
        if enrol_date:
            fee=fees[course]
            discount=fee*rng.choices([0,5,10,15,20],[30,24,25,15,6])[0]//100
            net=fee-discount
            fully_paid=rng.random()<0.72
            if fully_paid:
                paid=net; due=None
                method=rng.choices(['UPI','Credit Card','Debit Card','Net Banking','Bank Transfer','EMI','Cash'],[30,18,12,15,13,8,4])[0]
            else:
                paid=net*rng.choice([25,40,50,60,75])//100
                due=enrol_date+timedelta(days=rng.choice([30,60,90,120]))
                method=rng.choices(['UPI','Credit Card','Net Banking','Bank Transfer','EMI'],[15,10,10,10,55])[0]
            enrolments.append((0,i,enrol_date,fee,discount,paid,method,due))
    enrolments.sort(key=lambda r:(r[2],r[1]))
    enrolments=[(i,*r[1:]) for i,r in enumerate(enrolments,1)]
    targets=[]
    for year,months in [(2025,range(1,13)),(2026,range(1,12))]:
        for month in months:
            for staff in range(1,31):
                n=rng.choices([3,4,5],[40,50,10])[0]
                targets.append((len(targets)+1,staff,date(year,month,1),n,n*rng.choice([50000,55000,60000])))
    data={'counsellors':counsellors,'courses':courses,'leads':leads,'enrolments':enrolments,'sales_targets':targets}
    # Verify core integrity before writing any files.
    assert {k:len(v) for k,v in data.items()}=={'counsellors':30,'courses':8,'leads':15000,'enrolments':2250,'sales_targets':690}
    assert Counter(r[9] for r in leads)==STATUS_COUNTS
    lead_map={r[0]:r for r in leads}; staff_map={r[0]:r for r in counsellors}
    assert all(START<=r[8]<=END and r[8]>=staff_map[r[7]][4] and r[6] in fees and (r[10] is None or r[8]<=r[10]<=END) and (r[11] is None or r[11]>=max(r[8],r[10] or r[8])) for r in leads)
    assert {r[1] for r in enrolments}=={r[0] for r in leads if r[9]=='Enrolled'}
    assert all(lead_map[r[1]][8]<=r[2]<=END and r[3]==fees[lead_map[r[1]][6]] and 0<=r[5]<=r[3]-r[4] and (r[7] is None or r[7]>=r[2]) for r in enrolments)
    assert len({(r[1],r[2]) for r in targets})==690
    for table,rows in data.items():
        write_csv(ROOT/'data'/'cleaned'/f'{table}.csv',table,rows)
    # Separate practice file: deliberate quality issues, never import directly.
    raw=[list(r) for r in leads]
    for i in rng.sample(range(len(raw)),300): raw[i][4]=' '+raw[i][4].upper()+' '
    for i in rng.sample(range(len(raw)),200): raw[i][5]=raw[i][5].lower()
    for i in rng.sample(range(len(raw)),100): raw[i][2]=None
    raw.extend(list(leads[i]) for i in rng.sample(range(len(leads)),75))
    rng.shuffle(raw)
    write_csv(ROOT/'data'/'raw'/'leads_raw.csv','leads',raw)
    sql=ROOT/'sql'/'02_data_insertion.sql'; sql.parent.mkdir(parents=True,exist_ok=True)
    with sql.open('w',encoding='utf-8') as f:
        f.write('-- Run ONCE after Phase 01, on empty tables. No existing data is deleted.\nUSE enrolliq;\nSET NAMES utf8mb4;\nSET @old_sql_mode = @@SESSION.sql_mode;\nSET SESSION sql_mode = REPLACE(@@SESSION.sql_mode, \'NO_BACKSLASH_ESCAPES\', \'\');\nSTART TRANSACTION;\n\n')
        for table,rows in data.items():
            for start in range(0,len(rows),500):
                f.write(f'INSERT INTO `{table}` ('+', '.join(f'`{c}`' for c in COLS[table])+') VALUES\n')
                f.write(',\n'.join('('+', '.join(map(literal,r))+')' for r in rows[start:start+500])+';\n\n')
        f.write('COMMIT;\nSET SESSION sql_mode = @old_sql_mode;\n')
    booked=sum(r[3]-r[4] for r in enrolments); paid=sum(r[5] for r in enrolments)
    summary = '\n'.join([*(f'{k}: {len(v):,}' for k,v in data.items()),f'Raw leads: {len(raw):,}',f'Booked revenue INR: {booked:,}',f'Collected INR: {paid:,}',f'Outstanding INR: {booked-paid:,}',f'Enrolment target total: {sum(r[3] for r in targets):,}',f'Revenue target INR: {sum(r[4] for r in targets):,}'])
    (ROOT/'validation_summary.txt').write_text(summary+'\n',encoding='utf-8')
    print(summary)

if __name__=='__main__': main()
