#!/usr/bin/perl
# scripts/3rd/aic8800_reord_fix.pl <path>/aic8800_fdrv/rwnx_rx.c
#
# Исправление утечки буферов переупорядочивания (recv_msdu) в драйвере AIC8800,
# режим клиента (STA). Вызывается из prepare_aic8800.sh.
#
# 1. Утечка. reord_process_unit() при skb->len <= 14 (пустой кадр, например QoS Null,
#    помеченный прошивкой как требующий переупорядочивания) освобождает skb и выходит,
#    НЕ возвращая pframe в пул. В режиме STA вызывающий код результат не проверяет,
#    поэтому каждый такой кадр навсегда отнимает один буфер. Когда пул кончается,
#    драйвер пишет "no pframe" и выбрасывает весь входящий трафик до сброса чипа.
#    Исправление: такие кадры отбрасываем ДО выделения pframe.
# 2. Страховка. Если пул всё же исчерпан (другая утечка), кадр доставляется без
#    переупорядочивания, а не выбрасывается: связь продолжает работать.
# 3. Счётчики (только чтение) в /sys/module/aic8800_fdrv/parameters/:
#      reord_inuse  — буферов занято сейчас (норма: единицы–десятки; рост = утечка)
#      reord_short  — сколько коротких кадров отброшено (раньше каждый = утечка)
#      reord_bypass — сколько кадров доставлено в обход пустого пула
use strict;
use warnings;

my $f = shift or die "usage: $0 rwnx_rx.c\n";
open(my $in, '<', $f) or die "$f: $!\n";
my $s = do { local $/; <$in> };
close($in);

die "$f: уже пропатчен\n" if $s =~ /AICWF_REORD_FIX/;

my $params = <<'EOF';
/* AICWF_REORD_FIX: diagnostic counters */
static int aicwf_reord_inuse;
static int aicwf_reord_short;
static int aicwf_reord_bypass;
module_param_named(reord_inuse, aicwf_reord_inuse, int, 0444);
module_param_named(reord_short, aicwf_reord_short, int, 0444);
module_param_named(reord_bypass, aicwf_reord_bypass, int, 0444);

EOF

# 1) счётчик занятых буферов: free (под freeq_lock)
$s =~ s/^(void reord_rxframe_free\(spinlock_t \*lock, struct list_head \*q, struct list_head \*list\)\s*\{\s*spin_lock_bh\(lock\);\s*list_add\(list, q\);)/${params}$1\n\taicwf_reord_inuse--;/m
	or die "$f: не найден reord_rxframe_free\n";

# 2) счётчик занятых буферов: alloc (под freeq_lock)
$s =~ s/(\brxframe = list_entry\(q->next, struct recv_msdu, rxframe_list\);\s*list_del_init\(q->next\);)/$1\n\taicwf_reord_inuse++;/
	or die "$f: не найден reord_rxframe_alloc\n";

# 3) ветка STA в приёме данных
my $re = qr{
	^([ \t]*)if\ \(is_qos\ &&\ hw_rxhdr->flags_need_reord\)\ \{\s*
	struct\ recv_msdu\ \*pframe;\s*
	pframe\ =\ reord_rxframe_alloc\(&rx_priv_tmp->freeq_lock,\ &rx_priv_tmp->rxframes_freequeue\);\s*
	if\ \(!pframe\)\ \{\s*
	txrx_err\("no\ pframe\\n"\);\s*
	dev_kfree_skb\(skb\);\s*
	return\ -1;\s*
	\}
	(.*?reord_process_unit\(pframe,\ \(struct\ aicwf_rx_priv\ \*\)rx_priv,\ skb,\ seq_num,\ tid,\ 1,\ hw_rxhdr->flags_is_amsdu\);)
}xms;

sub sta_fix {
	my ($i, $rest) = @_;
	return
	"${i}if (is_qos && hw_rxhdr->flags_need_reord && skb->len <= 14) {\n" .
	"${i}\t/* AICWF_REORD_FIX: reord_process_unit() would drop it without returning pframe to the pool */\n" .
	"${i}\taicwf_reord_short++;\n" .
	"${i}\tdev_kfree_skb(skb);\n" .
	"${i}} else if (is_qos && hw_rxhdr->flags_need_reord) {\n" .
	"${i}\tstruct recv_msdu *pframe;\n" .
	"${i}\tpframe = reord_rxframe_alloc(&rx_priv_tmp->freeq_lock, &rx_priv_tmp->rxframes_freequeue);\n" .
	"${i}\tif (!pframe) {\n" .
	"${i}\t\t/* AICWF_REORD_FIX: pool exhausted - deliver without reordering instead of dropping */\n" .
	"${i}\t\taicwf_reord_bypass++;\n" .
	"${i}\t\tif (net_ratelimit())\n" .
	"${i}\t\t\tpr_warn(\"aicwf: reord pool empty (inuse %d), bypass reorder\\n\", aicwf_reord_inuse);\n" .
	"${i}\t\tif (!rwnx_rx_data_skb(rwnx_hw, rwnx_vif, skb, hw_rxhdr) && !hw_rxhdr->flags_is_amsdu)\n" .
	"${i}\t\t\tdev_kfree_skb(skb);\n" .
	"${i}\t} else {" . $rest . "\n" .
	"${i}\t}";
}
$s =~ s/$re/sta_fix($1, $2)/e
	or die "$f: не найдена ветка STA с \"no pframe\"\n";

open(my $out, '>', $f) or die "$f: $!\n";
print $out $s;
close($out);
print "aic8800_reord_fix: $f patched\n";
