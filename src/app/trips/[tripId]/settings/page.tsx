import { notFound } from "next/navigation";
import { createInviteAction } from "@/app/actions";
import { TripHeader } from "@/components/TripHeader";
import { getTripWorkspace } from "@/data/tripRepository";
import { roleLabels } from "@/lib/constants";

type SettingsPageProps = {
  readonly params: Promise<{ readonly tripId: string }>;
};

export default async function SettingsPage({ params }: SettingsPageProps) {
  const { tripId } = await params;
  const workspace = await getTripWorkspace(tripId);
  if (workspace === null) {
    notFound();
  }
  const { trip, members } = workspace;

  return (
    <section className="page-shell">
      <TripHeader trip={trip} />
      <div className="split-layout">
        <section className="narrow-card">
          <p className="section-kicker">Invite policy</p>
          <h2>초대 링크는 viewer로만 참여</h2>
          <p>만료일, 최대 사용 횟수, 즉시 비활성화를 Edge Function/RPC에서 원자적으로 처리합니다.</p>
          <code>/trips/invite/demo-secure-token</code>
          <form className="stacked-form" action={createInviteAction}>
            <input name="tripId" type="hidden" value={trip.id} />
            <label>
              이메일 제한(선택)
              <input name="email" type="email" placeholder="friend@example.com" />
            </label>
            <div className="form-row">
              <label>
                만료(일)
                <input name="expiresInDays" type="number" min="1" max="30" defaultValue="7" required />
              </label>
              <label>
                최대 사용
                <input name="maxUses" type="number" min="1" max="100" defaultValue="10" required />
              </label>
            </div>
            <button className="button button--dark" type="submit">viewer 초대 링크 생성</button>
          </form>
        </section>
        <section className="member-list">
          <h2>멤버 권한</h2>
          {members.map((member) => (
            <div key={member.id}>
              <span>{member.name}</span>
              <strong>{roleLabels[member.role]}</strong>
              <small>{member.uploadCount} uploads</small>
            </div>
          ))}
        </section>
      </div>
    </section>
  );
}
